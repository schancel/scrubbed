/// Experimental explicit source lazy-image reference authority. This helper
/// neither selects nodes, rewrites the source map, fetches URLs nor executes
/// SVG/CSS/JS. Ordinary safe src rendering remains the first authority.
module effects.html_source_image_reference;

import effects.html_tree : HtmlNodeKind, HtmlTree, HtmlNode;
import effects.html_tree_walk : attribute, safeTarget, white;
import effects.html_semantic_features : SemanticAnalysis, SemanticNodeFlag;
import std.base64 : Base64;
import std.utf : UTFException;

private bool sameAscii(string a,string b) pure nothrow @nogc {
    if (a.length!=b.length) return false;
    foreach(i,c;a) {
        char x=c,y=b[i];
        if(x>='A'&&x<='Z') x+=cast(char)('a'-'A');
        if(y>='A'&&y<='Z') y+=cast(char)('a'-'A');
        if(x!=y)return false;
    }
    return true;
}
private string trimAscii(string s) pure {
    while(s.length&&white(s[0]))s=s[1..$];
    while(s.length&&white(s[$-1]))s=s[0..$-1];
    return s;
}
private bool token(string values,string wanted) pure {
    size_t p;
    while(p<values.length){
        while(p<values.length&&white(values[p]))++p;
        const b=p;
        while(p<values.length&&!white(values[p]))++p;
        if(sameAscii(values[b..p],wanted))return true;
    }
    return false;
}
private bool prefix(string text,string wanted) pure nothrow @nogc {
    return text.length>=wanted.length && text[0..wanted.length]==wanted;
}
private bool absoluteImageTarget(string value) pure {
    if(!safeTarget(value) || value.length>2048) return false;
    size_t start=prefix(value,"https://")?8:prefix(value,"http://")?7:0;
    if(!start || start==value.length)return false;
    size_t hostEnd=start;
    while(hostEnd<value.length&&value[hostEnd]!='/'&&value[hostEnd]!='?'&&value[hostEnd]!='#'){
        if(value[hostEnd]=='@' || value[hostEnd]==',')return false;
        ++hostEnd;
    }
    if(hostEnd==start)return false;
    foreach(c;value)if(c==',')return false; // narrow unambiguous srcset grammar
    return true;
}

/// Decode only a tiny, inert empty SVG placeholder and validate its entire
/// ASCII grammar. Never parse external content or render the data URI.
private bool emptyPixelSvg(string src) pure {
    enum media="data:image/svg+xml;base64,";
    if(!prefix(src,media)||src.length>256||src.length<=media.length)return false;
    auto encoded=src[media.length..$];
    ubyte[] decoded;
    try decoded=Base64.decode(encoded); catch(Exception) return false;
    if(decoded.length>160)return false;
    auto value=trimAscii(cast(string)decoded);
    if(!prefix(value,"<svg")||value.length<=4||!white(value[4]))return false;
    size_t i=4;
    bool ns,width,height;
    while(i<value.length){
        while(i<value.length&&white(value[i]))++i;
        if(i==value.length)return false;
        if(value[i]=='>'){
            ++i;
            return ns&&width&&height&&trimAscii(value[i..$])=="</svg>";
        }
        if(value[i]=='/'&&i+1<value.length&&value[i+1]=='>')
            return ns&&width&&height&&i+2==value.length;
        const b=i;
        while(i<value.length&&value[i]!='='&&!white(value[i]))++i;
        const key=value[b..i];
        while(i<value.length&&white(value[i]))++i;
        if(i>=value.length||value[i++]!='=')return false;
        while(i<value.length&&white(value[i]))++i;
        if(i>=value.length||(value[i]!='\''&&value[i]!='"'))return false;
        const quote=value[i++];const start=i;
        while(i<value.length&&value[i]!=quote)++i;
        if(i==value.length)return false;
        const literal=value[start..i++];
        if(key=="xmlns"){if(ns||literal!="http://www.w3.org/2000/svg")return false;ns=true;}
        else if(key=="width"){if(width||literal!="1")return false;width=true;}
        else if(key=="height"){if(height||literal!="1")return false;height=true;}
        else return false;
        // Attributes must follow XML token boundaries, not glued strings.
        if(i<value.length&&!white(value[i])&&value[i]!='>'&&value[i]!='/')return false;
    }
    return false;
}

/// Validate the scalar portion of a pinned native lazy-image witness at a
/// serialized data boundary. This is not a source-tree authority proof.
package bool validSerializedLazyImageWitness(string placeholder, string target, uint width) pure {
    return width > 0 && width <= 100000 && emptyPixelSvg(placeholder) && absoluteImageTarget(target);
}

/// A bounded, width-descriptor-only source srcset corroboration. No URL
/// resolution, responsive layout computation or arbitrary data-attribute
/// precedence. The exact data-src must occur once among valid unique slots.
private uint corroboratedWidthCandidates(string set,string target) pure {
    if(!set.length||set.length>8192)return false;
    size_t at;uint count,matches,matchedWidth;
    uint[64] widths;
    string[64] uris;
    while(at<set.length){
        size_t end=at;
        while(end<set.length&&set[end]!=',')++end;
        auto item=trimAscii(set[at..end]);
        if(!item.length||count==widths.length)return false;
        size_t sep;
        while(sep<item.length&&!white(item[sep]))++sep;
        if(!sep||sep==item.length)return false;
        auto url=item[0..sep],descriptor=trimAscii(item[sep..$]);
        if(!absoluteImageTarget(url)||descriptor.length<2||descriptor[$-1]!='w')return false;
        uint w;
        foreach(c;descriptor[0..$-1]){
            if(c<'0'||c>'9'||w>100000)return false;
            w=w*10+cast(uint)(c-'0');
        }
        if(!w||w>100000)return false;
        foreach(i;0..count)if(widths[i]==w||uris[i]==url)return false;
        widths[count]=w;uris[count]=url;++count;
        if(url==target){++matches;matchedWidth=w;}
        if(end==set.length)break;
        at=end+1;
        if(at==set.length)return false;
    }
    return count>=2&&matches==1?matchedWidth:0;
}

private bool ambiguousPath(const ref HtmlNode node) pure {
    foreach(tag;["nav","aside","header","footer","form","dialog","button","template","iframe",
                  "object","embed","canvas","summary","details","textarea","select","input",
                  "video","audio","label"])
        if(node.name==tag)return true;
    foreach(marker;["related","related-content","related_content","sidebar","side-column","right-column",
                     "comments","comment","comment-list","reader-comments","advertisement","ad","sponsored",
                     "commentlist","messageList","wp-block-comments","forum","forum-post",
                     "hidden","is-hidden","visually-hidden","sr-only","display-none","d-none",
                     "tab","tabs","tab-panel","tab_panel","tab-content","tab_content","tab-pane",
                     "tab_pane","page-tabs","page_tabs","collapse","collapsed","tabpanel",
                     "side-col","side_col","side_column","right-col","right_col","right_column",
                     "related-links","related-articles","related_articles","recommended-content",
                     "recommendations","modal","popover","dialog"])
        if(token(attribute(node,"class"),marker)||token(attribute(node,"id"),marker))return true;
    // Match explicit reader/side/presentation aliases already denied by the
    // native document-support authority. Do not infer from arbitrary substrings.
    const label=attribute(node,"aria-label");
    foreach(marker;["sidebar","related","recommended","recommendations","sponsored","advertisement",
                    "comments","comment","forum"])
        if(token(label,marker))return true;
    if(token(label,"column")&&(token(label,"side")||token(label,"right")))return true;
    if(token(label,"reader")&&token(label,"replies"))return true;
    const id=attribute(node,"id");
    if(id.length>5&&sameAscii(id[0..5],"tabs-"))return true;
    auto role=attribute(node,"role");
    if(role.length && !((node.name=="img"&&role=="img")||(node.name=="figure"&&role=="figure")||
            (node.name=="a"&&role=="link")||role=="main"||role=="article"||role=="group"||role=="region"))return true;
    foreach(ref const attr;node.attributes){
        if(attr.name=="hidden"||attr.name=="popover"||attr.name=="aria-modal"||
                attr.name=="contenteditable"||attr.name=="aria-haspopup"||attr.name=="popovertarget"||
                attr.name=="aria-controls"||attr.name=="tabindex"||
                (attr.name=="aria-expanded"&&sameAscii(attr.value,"false")))return true;
        if(attr.name=="aria-hidden"&&!sameAscii(attr.value,"false"))return true;
        if(attr.name.length>2&&attr.name[0..2]=="on")return true;
    }
    // Do not guess CSS state. Any explicit visibility-affecting declaration
    // is ambiguous; unrelated dimension/custom declarations are harmless.
    auto style=attribute(node,"style");
    size_t at;
    while(at<style.length){
        size_t end=at;while(end<style.length&&style[end]!=';')++end;
        size_t col=at;while(col<end&&style[col]!=':')++col;
        if(col<end){
            auto key=trimAscii(style[at..col]);
            foreach(property;["display","visibility","opacity","content-visibility","clip","clip-path"])
                if(sameAscii(key,property))return true;
        }
        at=end<style.length?end+1:end;
    }
    return false;
}

/// Return the exact source-declared lazy reference only for a retained native
/// figure image with a proven empty placeholder and corroborated source URI.
/// Null never authorizes fallback to an unsafe target.
private string sourceLazyImageReference(const ref HtmlTree tree,size_t index) pure {
    if(index>=tree.nodes.length)return null;
    const ref node=tree.nodes[index];
    if(node.kind!=HtmlNodeKind.element||node.name!="img")return null;
    const src=attribute(node,"src");
    if(!emptyPixelSvg(src)||!token(attribute(node,"class"),"lazyload")||
            attribute(node,"srcset").length)return null;
    const target=attribute(node,"data-src");
    if(!absoluteImageTarget(target)||!corroboratedWidthCandidates(attribute(node,"data-srcset"),target))return null;
    bool figure;
    for(size_t p=index;p!=size_t.max;p=tree.nodes[p].parentIndex){
        if(p>=tree.nodes.length||ambiguousPath(tree.nodes[p]))return null;
        if(tree.nodes[p].name=="figure")figure=true;
        const parent=tree.nodes[p].parentIndex;
        if(parent!=size_t.max&&parent>=p)return null;
    }
    return figure?target:null;
}

package struct SourceLazyImageReference {
    size_t node, figure, articleOwner;
    string placeholder, target;
    uint matchedWidth;
}
private size_t nativeArticleOwner(const ref HtmlTree source,size_t index) pure {
    size_t owner=size_t.max;
    for(size_t p=index;p!=size_t.max;p=source.nodes[p].parentIndex){
        if(p>=source.nodes.length)return size_t.max;
        // A distinct explicit ARIA article is an ownership conflict even
        // when native HTML also places it within one outer article. Only
        // a concordant role on the native article itself is admissible.
        if(source.nodes[p].name!="article"&&token(attribute(source.nodes[p],"role"),"article"))
            return size_t.max;
        if(source.nodes[p].name=="article"){
            if(owner!=size_t.max)return size_t.max;
            owner=p;
        }
        auto parent=source.nodes[p].parentIndex;
        if(parent!=size_t.max&&parent>=p)return size_t.max;
    }
    return owner;
}
package SourceLazyImageReference sourceOwnedLazyImageFromFacts(const ref HtmlTree source,
        const ref SemanticAnalysis facts,size_t root,size_t image) pure {
    if(!facts.valid||facts.nodes.length!=source.nodes.length||root>=source.nodes.length||
            image<root||image>=facts.nodes[root].subtreeEnd||image>=source.nodes.length)return SourceLazyImageReference.init;
    auto owner=nativeArticleOwner(source,root);
    if(owner==size_t.max||nativeArticleOwner(source,image)!=owner)return SourceLazyImageReference.init;
    auto target=sourceLazyImageReference(source,image);
    if(!target.length)return SourceLazyImageReference.init;
    size_t figure=size_t.max;
    for(size_t p=image;p!=size_t.max;p=source.nodes[p].parentIndex){
        const ref f=facts.nodes[p];
        if(f.has(SemanticNodeFlag.hidden)||f.has(SemanticNodeFlag.discussion)||f.has(SemanticNodeFlag.reply)||
            f.has(SemanticNodeFlag.nav)||f.has(SemanticNodeFlag.chrome))return SourceLazyImageReference.init;
        foreach(ref const attr;source.nodes[p].attributes)if(attr.name=="itemscope") {
            if(p!=owner)return SourceLazyImageReference.init;
            auto type=attribute(source.nodes[p],"itemtype");
            if(type!="https://schema.org/Article"&&type!="http://schema.org/Article"&&
               type!="https://schema.org/NewsArticle"&&type!="http://schema.org/NewsArticle"&&
               type!="https://schema.org/BlogPosting"&&type!="http://schema.org/BlogPosting")
                return SourceLazyImageReference.init;
        }
        if(source.nodes[p].name=="figure"&&figure==size_t.max)figure=p;
    }
    if(figure==size_t.max||figure<root)return SourceLazyImageReference.init;
    return SourceLazyImageReference(image,figure,owner,attribute(source.nodes[image],"src"),target,
        corroboratedWidthCandidates(attribute(source.nodes[image],"data-srcset"),target));
}

unittest {
    import effects.html_tree : parseHtml;
    import std.array : replace;
    enum svg="<svg xmlns='http://www.w3.org/2000/svg' width='1' height='1'></svg>";
    string placeholder="data:image/svg+xml;base64,"~Base64.encode(cast(const(ubyte)[])svg).idup;
    string img="<img class='lazyload' src='"~placeholder~"' data-src='https://example.invalid/large.png' "~
        "data-srcset='https://example.invalid/small.png 100w, https://example.invalid/large.png 900w' alt='Photo'>";
    bool accepted(string markup){
        auto p=parseHtml(cast(const(ubyte)[])markup);
        assert(p.isParsed);
        foreach(i,ref const n;p.tree.nodes)if(n.name=="img")return sourceLazyImageReference(p.tree,i).length!=0;
        return false;
    }
    string positive="<figure>"~img~"</figure>";
    assert(accepted(positive));
    assert(!accepted(img));
    foreach(bad;[
        positive.replace("lazyload","lazy-image"),
        positive.replace("data-srcset=","srcset="),
        positive.replace(" 900w"," 100w"),
        positive.replace(" 900w"," 2x"),
        positive.replace("https://example.invalid/large.png 900w","https://example.invalid/other.png 900w"),
        positive.replace("https://example.invalid/large.png","javascript:alert(1)"),
        positive.replace("https://example.invalid/large.png","https://user@example.invalid/large.png"),
        positive.replace("<figure>","<figure hidden>"),
        positive.replace("<figure>","<figure class='related-content'>"),
        positive.replace("<figure>","<figure style='display:none'>"),
        "<aside>"~positive~"</aside>",
        positive.replace(placeholder,"https://example.invalid/real.png"),
        positive.replace(placeholder,"data:image/svg+xml;base64,"~Base64.encode(cast(const(ubyte)[])("<svg xmlns='http://www.w3.org/2000/svg' width='1' height='1'><path d='M0 0'/></svg>")).idup)
    ])assert(!accepted(bad));
}
