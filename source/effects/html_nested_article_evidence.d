/// Opt-in detached nested-article card evidence (`recover-nested-article-cards`).
/// Do not turn auxiliary source links into independently ingested articles.
/// The contract partitions only the exact accepted prior map; the complete
/// observed parsed DOM for each separated card is preserved independently.
module effects.html_nested_article_evidence;

import effects.html_tree : HtmlTree, HtmlNode, HtmlNodeKind, HtmlAttribute, maxNodes;
import effects.html_tree_walk : attribute;
import effects.html_editorial_clusters : responsiveVisibilityAmbiguity, normalizedTitle,
    publicationMetaRoleSafe, duplicateVisibleHeading, unicodeUnits, publicationDateLiteral;
import effects.html_main_content : MainContentStatus, SelectedContentWithSourceNodes,
    selectedContentTreeWithSourceNodes, explicitEditorialRecoveryVisibilityBoundary, sectioningBlockTag;
import effects.html_markdown : renderMarkdownFrom, HtmlMarkdownOutputLimit, MarkdownRenderOptions;
import effects.html_semantic_features : SemanticAnalysis, SemanticNodeFlag;
import effects.html_semantic_blocks : SemanticRegion, SemanticRegionKind;

enum string nestedArticleCardsSectionV1 = "nested-article-cards:v1";
private enum none = size_t.max;
private enum maxCards=16;
private enum maxRawCardNodes=4096;
private enum maxRawTotalNodes=16384;
private enum maxRawTotalBytes=2*1024*1024;

package struct DetachedNativeArticleCard {
    size_t sourceRoot;
    size_t headingSource;
    string declaredHeadingHref; // source evidence, never a fetched/verified article
    SelectedContentWithSourceNodes retained; // exact legacy nodes inside card
    SelectedContentWithSourceNodes observed; // exact parsed source subtree, not original HTML bytes
}

package struct DetachedNativeArticleEvidence {
    SemanticRegion primary; // compatibility only, no article owner assertion
    DetachedNativeArticleCard[] cards;
}

private bool asciiEqual(string a,string b) pure nothrow @nogc {
    if(a.length!=b.length)return false;
    foreach(i,x0;a){char x=x0,y=b[i];if(x>='A'&&x<='Z')x+='a'-'A';
        if(y>='A'&&y<='Z')y+='a'-'A';if(x!=y)return false;}
    return true;
}

private struct UrlIdentity {
    string scheme,host,path;
    bool valid;
}
/// Distinguish only strict absolute unambiguous source paths. No network,
/// redirect inference, query aliases, fragment aliases or URL decoding.
private UrlIdentity identity(string value) pure {
    import std.algorithm.searching : canFind;
    UrlIdentity outp;
    size_t start;
    if(value.length>8&&asciiEqual(value[0..8],"https://"))start=8;
    else if(value.length>7&&asciiEqual(value[0..7],"http://"))start=7;
    else return outp;
    outp.scheme=value[0..start-3];
    size_t slash=start;
    while(slash<value.length&&value[slash]!='/')++slash;
    if(slash==start||slash==value.length)return outp;
    outp.host=value[start..slash];
    foreach(c;outp.host)if(!(c>='A'&&c<='Z')&&!(c>='a'&&c<='z')&&
        !(c>='0'&&c<='9')&&c!='.'&&c!='-')return UrlIdentity.init;
    // Host lexical identity only; empty labels or leading/trailing
    // hyphens are not an admissible canonical source declaration.
    size_t begin;
    foreach(i,c;outp.host)if(c=='.'){
        if(i==begin||outp.host[begin]=='-'||outp.host[i-1]=='-')return UrlIdentity.init;
        begin=i+1;
    }
    if(begin==outp.host.length||outp.host[begin]=='-'||outp.host[$-1]=='-')return UrlIdentity.init;
    auto path=value[slash..$];
    foreach(c;path)if(!(c>='A'&&c<='Z')&&!(c>='a'&&c<='z')&&
        !(c>='0'&&c<='9')&&c!='/'&&c!='-'&&c!='_'&&c!='.'&&c!='~')
        return UrlIdentity.init;
    if(path.canFind("//")||path.canFind("/./")||path.canFind("/../")||
        (path.length>=2&&path[$-2..$]=="/.")||(path.length>=3&&path[$-3..$]=="/.."))
        return UrlIdentity.init;
    if(path.length>1&&path[$-1]=='/')path=path[0..$-1];
    outp.path=path;outp.valid=true;
    return outp;
}

private bool foreignScope(const ref HtmlNode node) pure {
    foreach(ref const a;node.attributes)
        if(a.name=="itemscope"||a.name=="itemprop"||a.name=="itemtype"||
           a.name=="itemref"||a.name=="itemid"||a.name=="typeof"||
           a.name=="property"||a.name=="about"||a.name=="resource"||
           a.name=="popover"||a.name=="aria-modal"||a.name=="role")return true;
    return false;
}
private bool safeNode(const ref HtmlTree source,const ref SemanticAnalysis facts,
        size_t i,bool allowArticle=false) pure {
    const ref n=source.nodes[i];const ref f=facts.nodes[i];
    if(f.has(SemanticNodeFlag.hidden)||f.has(SemanticNodeFlag.nav)||
        f.has(SemanticNodeFlag.chrome)||f.has(SemanticNodeFlag.discussion)||
        f.has(SemanticNodeFlag.reply)||foreignScope(n)||
        explicitEditorialRecoveryVisibilityBoundary(n))return false;
    foreach(tag;["aside","footer","nav","form","textarea","button","input","select",
            "iframe","dialog","menu","script","style","template"])
        if(n.name==tag)return false;
    if(!allowArticle&&(n.name=="article"||f.has(SemanticNodeFlag.article)))return false;
    if(responsiveVisibilityAmbiguity(n))return false;
    return true;
}
private bool inHead(const ref HtmlTree source,size_t index) pure {
    for(size_t p=source.nodes[index].parentIndex;p!=none;){
        if(p>=index)return false;
        if(source.nodes[p].name=="head")return true;
        if(source.nodes[p].name=="body")return false;
        auto q=source.nodes[p].parentIndex;if(q!=none&&q>=p)return false;p=q;
    }
    return false;
}
private UrlIdentity uniqueCanonical(const ref HtmlTree source) pure {
    UrlIdentity found;bool saw;
    foreach(i,ref const n;source.nodes){
        if(n.name!="link"||!asciiEqual(attribute(n,"rel"),"canonical")||!inHead(source,i))continue;
        if(saw || foreignScope(n))return UrlIdentity.init;
        foreach(ref const a;n.attributes)
            if(a.name=="name"||a.name=="http-equiv"||a.name=="rev")return UrlIdentity.init;
        saw=true;found=identity(attribute(n,"href"));
    }
    return found;
}
private string htmlTitleWhitespace(string value) pure {
    // HTML title equivalence includes the five ASCII whitespace code
    // points. std.uni.isSpace alone excludes control whitespace such as
    // tabs in ordinary pretty-printed source. Normalize those explicitly
    // without eliding any non-whitespace control or punctuation.
    import std.array:appender;
    auto text=appender!string;
    bool pending;
    foreach(c;value) {
        if(c==' '||c=='\t'||c=='\n'||c=='\r'||c=='\f'){
            pending=text.data.length!=0;continue;
        }
        if(pending)text.put(' ');
        pending=false;text.put(c);
    }
    return normalizedTitle(text.data);
}
private bool outerPublicationWitness(const ref HtmlTree source,const ref SemanticAnalysis facts,
        size_t outer,size_t priorRoot) pure {
    string title;bool sawType,sawTitle;
    foreach(i,ref const n;source.nodes){
        if(n.name!="meta"||!inHead(source,i))continue;
        const prop=attribute(n,"property");
        if(asciiEqual(prop,"og:type")){
            if(sawType||!publicationMetaRoleSafe(n,true)||
                !asciiEqual(attribute(n,"content"),"article"))return false;
            sawType=true;
        }else if(asciiEqual(prop,"og:title")){
            if(sawTitle||!publicationMetaRoleSafe(n,true))return false;
            sawTitle=true;title=htmlTitleWhitespace(attribute(n,"content"));
        }
    }
    if(!sawType||!sawTitle||!title.length)return false;
    const outerEnd=facts.nodes[outer].subtreeEnd;
    if(outerEnd<=outer||outerEnd>source.nodes.length)return false;
    // Native main can provide a direct, unique sibling header for the
    // page's sole outer article. No generic page-wide shared ancestor
    // may lend identity. Native article's own H1 remains preferred.
    size_t mainRoot=none;
    for(size_t p=source.nodes[outer].parentIndex;p!=none;){
        if(source.nodes[p].name=="main"){
            if(mainRoot!=none)return false;
            mainRoot=p;
        }
        const q=source.nodes[p].parentIndex;if(q!=none&&q>=p)return false;p=q;
    }
    const scopeRoot=mainRoot==none?outer:mainRoot;
    const end=facts.nodes[scopeRoot].subtreeEnd;
    if(end<=scopeRoot||end>source.nodes.length)return false;
    size_t match=none;
    foreach(i;scopeRoot+1..end){
        if(source.nodes[i].name=="article" && (i<outer||i>=outerEnd)){
            // Native ASIDE has explicit complementary semantics. Other
            // article cards in a source-declared complementary sidebar
            // cannot be alternate owners of the main title. Any other
            // outer article remains ambiguous.
            bool complementary;
            for(size_t p=source.nodes[i].parentIndex;p!=scopeRoot;){
                if(p==none||p>=i)return false;
                if(source.nodes[p].name=="aside"&&source.nodes[p].parentIndex==scopeRoot&&
                    !foreignScope(source.nodes[p])&&!responsiveVisibilityAmbiguity(source.nodes[p]))
                    complementary=true;
                const q=source.nodes[p].parentIndex;if(q>=p)return false;p=q;
            }
            if(!complementary)return false;
        }
        if(source.nodes[i].name!="h1"||
            htmlTitleWhitespace(duplicateVisibleHeading(source,facts,i))!=title)continue;
        if(match!=none)return false;
        const target=i>outer&&i<outerEnd?outer:mainRoot;
        if(target==none||(i>=priorRoot&&!(target==outer&&
            (priorRoot==outer||i<facts.nodes[priorRoot].subtreeEnd))))return false;
        bool directHeader;
        for(size_t p=i;p!=target;){
            if(!safeNode(source,facts,p))return false;
            const q=source.nodes[p].parentIndex;if(q<target||q>=p)return false;
            if(source.nodes[p].name=="header"&&q==target)directHeader=true;
            p=q;
        }
        if(target==mainRoot&&target!=outer&&!directHeader)return false;
        match=i;
    }
    return match!=none;
}
private bool headingTag(string name) pure nothrow @nogc {
    return name.length==2&&name[0]=='h'&&name[1]>='1'&&name[1]<='6';
}
private bool retainedRange(const ref SelectedContentWithSourceNodes legacy,size_t root,size_t stop,
        out size_t begin,out size_t end) pure {
    begin=none;end=none;
    foreach(i,s;legacy.sourceNodes){
        if(s>=root&&s<stop){if(begin==none)begin=i;end=i+1;}
        else if(begin!=none)break;
    }
    return begin!=none&&legacy.sourceNodes[begin]==root;
}
private void appendExact(ref SelectedContentWithSourceNodes part,const ref HtmlTree source,
        size_t index,size_t parent) pure {
    const ref n=source.nodes[index];
    part.tree.nodes~=HtmlNode(n.kind,parent,n.name,n.text,n.attributes.dup);
    part.sourceNodes~=index;
    part.tree.observedBytes+=HtmlNode.sizeof+n.name.length+n.text.length;
    foreach(ref const a;n.attributes)part.tree.observedBytes+=HtmlAttribute.sizeof+a.name.length+a.value.length;
}
private bool sameNode(const ref HtmlNode a,const ref HtmlNode b) pure {
    return a.kind==b.kind&&a.name==b.name&&a.text==b.text&&a.attributes==b.attributes;
}
private bool validLegacyMap(const ref HtmlTree source,const ref SelectedContentWithSourceNodes part,
        size_t expectedRoot) pure {
    if(!part.sourceNodes.length||part.sourceNodes.length!=part.tree.nodes.length||
        part.sourceNodes[0]!=expectedRoot)return false;
    foreach(i,o;part.sourceNodes){
        if(o>=source.nodes.length||(i&&o<=part.sourceNodes[i-1])||
            !sameNode(source.nodes[o],part.tree.nodes[i]))return false;
        const p=part.tree.nodes[i].parentIndex;
        if(i?(p>=i||part.sourceNodes[p]!=source.nodes[o].parentIndex):(p!=none))return false;
    }
    return true;
}
private bool cardTimeLiteral(string value) pure nothrow @nogc {
    // A native time label may supply compact contextual metadata only with
    // a valid literal calendar date/local timestamp/offset. Never infer a
    // date from its visible text or a malformed datetime attribute.
    if(value.length<10||value.length>64||!publicationDateLiteral(value[0..10]))return false;
    if(value.length==10)return true;
    if(value.length<16||(value[10]!='T'&&value[10]!=' ')||value[13]!=':')return false;
    bool digit(char c){return c>='0'&&c<='9';}
    int pairAt(size_t i){return (value[i]-'0')*10+value[i+1]-'0';}
    foreach(i;[11,12,14,15])if(!digit(value[i]))return false;
    if(pairAt(11)>23||pairAt(14)>59)return false;
    size_t at=16;
    if(at<value.length&&value[at]==':'){
        if(value.length<at+3||!digit(value[at+1])||!digit(value[at+2])||
            pairAt(at+1)>59)return false;
        at+=3;
        if(at<value.length&&value[at]=='.'){
            const start=++at;
            while(at<value.length&&digit(value[at]))++at;
            if(at==start)return false;
        }
    }
    if(at==value.length)return true;
    if(value[at]=='Z')return at+1==value.length;
    if(value[at]!='+'&&value[at]!='-')return false;
    const remaining=value.length-at;
    if(remaining!=5&&remaining!=6)return false;
    size_t minute=at+3;
    if(remaining==6&&value[minute++]!=':')return false;
    foreach(i;[at+1,at+2,minute,minute+1])if(!digit(value[i]))return false;
    return pairAt(at+1)<=23&&pairAt(minute)<=59;
}
private DetachedNativeArticleCard cardFromSource(const ref HtmlTree source,const ref SemanticAnalysis facts,
        const ref SelectedContentWithSourceNodes legacy,size_t root,size_t outer,
        UrlIdentity canonical) pure {
    const end=facts.nodes[root].subtreeEnd;
    if(end<=root||end>source.nodes.length||end-root>maxRawCardNodes)return DetachedNativeArticleCard.init;
    for(size_t p=root;p!=outer;){
        if(!safeNode(source,facts,p,p==root))return DetachedNativeArticleCard.init;
        const q=source.nodes[p].parentIndex;if(q<outer||q>=p)return DetachedNativeArticleCard.init;p=q;
    }
    if(facts.nodes[root].visibleTextBytes<24||
        facts.nodes[root].visibleTextBytes>4096||
        facts.nodes[root].linkTextBytes*2UL<facts.nodes[root].visibleTextBytes)
        return DetachedNativeArticleCard.init;
    size_t heading=none,anchor=none;
    foreach(i;root+1..end){
        if(facts.nodes[i].has(SemanticNodeFlag.hidden))continue;
        if(!safeNode(source,facts,i))return DetachedNativeArticleCard.init;
        if(source.nodes[i].name=="p"||source.nodes[i].name=="blockquote"||
            source.nodes[i].name=="table"||source.nodes[i].name=="ol"||source.nodes[i].name=="ul")
            return DetachedNativeArticleCard.init; // report-like content is not card evidence
        if(!headingTag(source.nodes[i].name))continue;
        if(heading!=none)return DetachedNativeArticleCard.init;
        heading=i;
    }
    if(heading==none||facts.nodes[heading].visibleTextBytes<12||
        facts.nodes[heading].linkTextBytes!=facts.nodes[heading].visibleTextBytes)
        return DetachedNativeArticleCard.init;
    const he=facts.nodes[heading].subtreeEnd;
    if(he<=heading||he>end)return DetachedNativeArticleCard.init;
    foreach(i;heading+1..he)if(source.nodes[i].name=="a"){
        if(anchor!=none)return DetachedNativeArticleCard.init;
        anchor=i;
    }
    if(anchor==none)return DetachedNativeArticleCard.init;
    // A native heading's ordinary hyperlink (or explicit single bookmark)
    // may identify its distinct local article scope. An author, license,
    // download, next/previous or mixed relation is not article evidence
    // merely because its URL differs.
    const rel=attribute(source.nodes[anchor],"rel");
    if(rel.length&&!asciiEqual(rel,"bookmark"))return DetachedNativeArticleCard.init;
    foreach(ref const a;source.nodes[anchor].attributes)
        if(a.name=="download"||a.name=="name"||a.name=="rev")
            return DetachedNativeArticleCard.init;
    string href=attribute(source.nodes[anchor],"href");
    auto target=identity(href);
    if(!target.valid||!asciiEqual(target.scheme,canonical.scheme)||
        !asciiEqual(target.host,canonical.host)||asciiEqual(target.path,canonical.path))
        return DetachedNativeArticleCard.init;
    // Compact metadata is not a license to detach a substantive
    // unlinked report wrapped in spans/divs. Outside the linked heading
    // accept only small linked labels, explicit native time declarations,
    // and tiny byline prefix/separator text; retain all as auxiliary.
    size_t outsideUnits,bylineUnits,timeUnits;
    foreach(i;root+1..end){
        if(i>=heading&&i<he)continue;
        const ref node=source.nodes[i];
        if(node.kind!=HtmlNodeKind.text||facts.nodes[i].has(SemanticNodeFlag.hidden))continue;
        const units=unicodeUnits(node.text);
        if(!units)continue;
        outsideUnits+=units;
        if(outsideUnits>120)return DetachedNativeArticleCard.init;
        if(facts.nodes[i].has(SemanticNodeFlag.inLink)){
            if(units>64)return DetachedNativeArticleCard.init;
            continue;
        }
        bool timeMarker,bylineMarker;
        for(size_t p=node.parentIndex;p!=root;){
            if(p<root||p>=i)return DetachedNativeArticleCard.init;
            if(source.nodes[p].name=="time"){
                const date=attribute(source.nodes[p],"datetime");
                if(cardTimeLiteral(date))timeMarker=true;
            }
            bylineMarker|=facts.nodes[p].has(SemanticNodeFlag.byline);
            const q=source.nodes[p].parentIndex;if(q>=p)return DetachedNativeArticleCard.init;p=q;
        }
        if(timeMarker){
            timeUnits+=units;
            if(units>40||timeUnits>80)return DetachedNativeArticleCard.init;
        }else if(bylineMarker){
            bylineUnits+=units;
            if(units>8||bylineUnits>24)return DetachedNativeArticleCard.init;
        }else return DetachedNativeArticleCard.init;
    }
    // A duplicate inaccessible thumbnail may exist in the exact observed
    // source. It never corroborates the title, but remains in raw/retained
    // auxiliary evidence. Permit only a source-declared same-target image
    // link with no text/control/foreign content.
    for(size_t i=root+1;i<end;){
        if(!facts.nodes[i].has(SemanticNodeFlag.hidden)){++i;continue;}
        const ref h=source.nodes[i];
        if(h.name!="a"||attribute(h,"aria-hidden")!="true"||
            attribute(h,"tabindex")!="-1"||attribute(h,"href")!=href||
            (attribute(h,"rel").length&&!asciiEqual(attribute(h,"rel"),"bookmark"))||
            foreignScope(h)||responsiveVisibilityAmbiguity(h))return DetachedNativeArticleCard.init;
        const stop=facts.nodes[i].subtreeEnd;
        if(stop<=i||stop>end)return DetachedNativeArticleCard.init;
        size_t images;
        foreach(j;i+1..stop){
            const ref n=source.nodes[j];
            if(foreignScope(n)||responsiveVisibilityAmbiguity(n)||
                n.parentIndex!=i)return DetachedNativeArticleCard.init;
            if(n.name=="img"){++images;continue;}
            if(n.kind!=HtmlNodeKind.text)return DetachedNativeArticleCard.init;
            foreach(ch;n.text)if(ch!=' '&&ch!='\t'&&ch!='\n'&&ch!='\r')
                return DetachedNativeArticleCard.init;
        }
        if(images!=1)return DetachedNativeArticleCard.init;
        i=stop;
    }
    size_t begin,stop;
    if(!retainedRange(legacy,root,end,begin,stop))return DetachedNativeArticleCard.init;
    bool keptHeading,keptAnchor;
    DetachedNativeArticleCard card;
    card.sourceRoot=root;card.headingSource=heading;card.declaredHeadingHref=href;
    foreach(i;begin..stop){
        const p=legacy.tree.nodes[i].parentIndex;
        if(i!=begin&&(p<begin||p>=i))return DetachedNativeArticleCard.init;
        appendExact(card.retained,source,legacy.sourceNodes[i],i==begin?none:p-begin);
        keptHeading|=legacy.sourceNodes[i]==heading;keptAnchor|=legacy.sourceNodes[i]==anchor;
    }
    if(!keptHeading||!keptAnchor||!validLegacyMap(source,card.retained,root))
        return DetachedNativeArticleCard.init;
    foreach(i;root..end){
        const parent=source.nodes[i].parentIndex;
        if(i!=root&&(parent<root||parent>=i))return DetachedNativeArticleCard.init;
        appendExact(card.observed,source,i,i==root?none:parent-root);
        if(card.observed.tree.observedBytes>maxRawTotalBytes)return DetachedNativeArticleCard.init;
    }
    if(!validLegacyMap(source,card.observed,root))return DetachedNativeArticleCard.init;
    return card;
}

/// Source-local proof only. No newly selected article, no link dereference,
/// and no deletion-only return: success contains every pre-existing retained
/// node exactly once across primary and auxiliary retained views.
package DetachedNativeArticleEvidence detachNativeArticleCardsFromFacts(const ref HtmlTree source,
        const ref SemanticAnalysis facts,MainContentStatus priorStatus,size_t priorRoot,
        scope const(size_t)[] excludedRoots=null,
        const(SelectedContentWithSourceNodes)* priorSelection=null) pure {
    DetachedNativeArticleEvidence result;
    const n=source.nodes.length;
    if(priorStatus!=MainContentStatus.selected||excludedRoots.length||!facts.valid||
        !n||n>maxNodes||facts.nodes.length!=n||priorRoot>=n)return result;
    size_t outer=none;
    for(size_t p=priorRoot;p!=none;){
        if(!safeNode(source,facts,p,source.nodes[p].name=="article"))return result;
        if(source.nodes[p].name=="article"){
            if(outer!=none)return result;
            outer=p;
        }
        auto q=source.nodes[p].parentIndex;if(q!=none&&q>=p)return result;p=q;
    }
    if(outer==none||!outerPublicationWitness(source,facts,outer,priorRoot))return result;
    auto canonical=uniqueCanonical(source);
    if(!canonical.valid)return result;
    auto legacy=priorSelection !is null ? *priorSelection : selectedContentTreeWithSourceNodes(source,priorRoot);
    if(!validLegacyMap(source,legacy,priorRoot))return result;
    // All actual retained nested native articles must qualify: do not
    // declare a partially detached set to be complete.
    size_t rawNodes,rawBytes;
    foreach(i,index;legacy.sourceNodes){
        if(index==outer||source.nodes[index].name!="article")continue;
        if(result.cards.length==maxCards)return DetachedNativeArticleEvidence.init;
        auto card=cardFromSource(source,facts,legacy,index,outer,canonical);
        if(!card.retained.sourceNodes.length)return DetachedNativeArticleEvidence.init;
        rawNodes+=card.observed.tree.nodes.length;rawBytes+=card.observed.tree.observedBytes;
        if(rawNodes>maxRawTotalNodes||rawBytes>maxRawTotalBytes)return DetachedNativeArticleEvidence.init;
        auto target=identity(card.declaredHeadingHref);
        foreach(ref prior;result.cards)
            if(asciiEqual(identity(prior.declaredHeadingHref).path,target.path))
                return DetachedNativeArticleEvidence.init;
        result.cards~=card;
    }
    if(!result.cards.length)return result;
    SelectedContentWithSourceNodes primary;
    auto remap=new size_t[legacy.sourceNodes.length];
    auto route=new bool[legacy.sourceNodes.length];
    size_t c;
    foreach(i,index;legacy.sourceNodes){
        while(c<result.cards.length&&index>=facts.nodes[result.cards[c].sourceRoot].subtreeEnd)++c;
        if(c<result.cards.length&&index>=result.cards[c].sourceRoot)continue;
        const p=legacy.tree.nodes[i].parentIndex;
        if(i&&(!route[p]||p>=i))return DetachedNativeArticleEvidence.init;
        route[i]=true;remap[i]=primary.sourceNodes.length;
        appendExact(primary,source,index,i?remap[p]:none);
    }
    if(!validLegacyMap(source,primary,priorRoot))return DetachedNativeArticleEvidence.init;
    // The primary must remain a substantive independently retained body.
    // A list/page whose only content was other cards cannot become a
    // successful empty compatibility extraction.
    size_t units, strongParagraphs, paragraphEnd, paragraphUnits;
    foreach(index;primary.sourceNodes){
        if(paragraphEnd&&index>=paragraphEnd){
            if(paragraphUnits>=40)++strongParagraphs;
            paragraphEnd=0;paragraphUnits=0;
        }
        if(source.nodes[index].name=="p"&&!facts.nodes[index].has(SemanticNodeFlag.hidden)){
            paragraphEnd=facts.nodes[index].subtreeEnd;paragraphUnits=0;
        }
        if(!paragraphEnd||source.nodes[index].kind!=HtmlNodeKind.text||
            facts.nodes[index].has(SemanticNodeFlag.hidden)||
            facts.nodes[index].has(SemanticNodeFlag.inLink))continue;
        const u=unicodeUnits(source.nodes[index].text);
        units+=u;paragraphUnits+=u;
    }
    if(paragraphEnd&&paragraphUnits>=40)++strongParagraphs;
    if(strongParagraphs<2||units<200)return DetachedNativeArticleEvidence.init;
    // Verify ordered union using the source ordinals, with no gaps or
    // duplicated pre-existing retained nodes.
    size_t pi,ci,ai;
    foreach(index;legacy.sourceNodes){
        if(pi<primary.sourceNodes.length&&primary.sourceNodes[pi]==index){++pi;continue;}
        while(ci<result.cards.length&&ai==result.cards[ci].retained.sourceNodes.length){++ci;ai=0;}
        if(ci>=result.cards.length||result.cards[ci].retained.sourceNodes[ai++]!=index)
            return DetachedNativeArticleEvidence.init;
    }
    if(pi!=primary.sourceNodes.length || ci>=result.cards.length ||
        ci+1!=result.cards.length || ai!=result.cards[ci].retained.sourceNodes.length)
        return DetachedNativeArticleEvidence.init;
    result.primary.kind=SemanticRegionKind.other;
    result.primary.compatibilityFallback=true;
    result.primary.sourceRoot=priorRoot;
    result.primary.tree=primary.tree;
    result.primary.sourceNodes=primary.sourceNodes;
    return result;
}

private struct CardJsonWriter {
    char[] bytes;
    size_t cap;
    bool ok = true;

    void put(string value) pure {
        if (!ok) return;
        if (value.length > cap - bytes.length) { ok = false; return; }
        bytes ~= value;
    }

    void ordinal(size_t value) pure {
        import std.conv : to;
        put(value.to!string);
    }

    void quote(string value) pure {
        if (!value.length) { put("null"); return; }
        import std.utf : validate, UTFException;
        try validate(value);
        catch (UTFException) { ok = false; return; }
        immutable hex = "0123456789abcdef";
        put("\"");
        foreach (ubyte c; cast(const(ubyte)[]) value) {
            if (!ok) break;
            if (c == '"' || c == '\\') {
                char[2] pair = ['\\', cast(char) c];
                put(cast(string) pair[]);
            } else if (c < 0x20) {
                char[6] control = ['\\', 'u', '0', '0', hex[c >> 4], hex[c & 15]];
                put(cast(string) control[]);
            } else {
                char[1] literal = [cast(char) c];
                put(cast(string) literal[]);
            }
        }
        put("\"");
    }
}

/// Encode detached nested-article card evidence as a bounded, canonical,
/// inert auxiliary JSON section. Returns null on any budget overflow,
/// malformed UTF-8, or invariant violation so callers fall back atomically.
package string encodeNestedArticleCardsV1(const ref DetachedNativeArticleEvidence evidence,
        const MarkdownRenderOptions renderOptions, size_t maxBytes) pure {
    if (!evidence.cards.length || evidence.cards.length > maxCards ||
            evidence.primary.sourceRoot >= maxNodes || !evidence.primary.sourceNodes.length)
        return null;
    if (maxBytes > maxRawTotalBytes) maxBytes = maxRawTotalBytes;
    auto w = CardJsonWriter(null, maxBytes);
    w.put(`{"version":"` ~ nestedArticleCardsSectionV1 ~
        `","role":"inert-auxiliary-card-evidence","ingestionAuthority":"none","primarySourceRoot":`);
    w.ordinal(evidence.primary.sourceRoot);
    w.put(`,"cards":[`);
    foreach (i, ref const card; evidence.cards) {
        if (!w.ok || card.sourceRoot >= maxNodes || card.headingSource >= maxNodes ||
                !card.declaredHeadingHref.length || !card.retained.sourceNodes.length ||
                !card.observed.sourceNodes.length)
            return null;
        HtmlTree renderTree;
        renderTree.observedBytes = card.retained.tree.observedBytes;
        renderTree.nodes.reserve(card.retained.tree.nodes.length);
        foreach (ref const node; card.retained.tree.nodes)
            renderTree.nodes ~= HtmlNode(node.kind, node.parentIndex,
                sectioningBlockTag(node.name) ? "div" : node.name, node.text, node.attributes.dup);
        string cardMd;
        try cardMd = renderMarkdownFrom(renderTree, 0, renderOptions);
        catch (HtmlMarkdownOutputLimit) return null;
        if (!cardMd.length) return null;
        if (i) w.put(",");
        w.put(`{"sourceRoot":`);
        w.ordinal(card.sourceRoot);
        w.put(`,"headingSource":`);
        w.ordinal(card.headingSource);
        w.put(`,"declaredHeadingHref":`);
        w.quote(card.declaredHeadingHref);
        w.put(`,"retainedSourceNodes":[`);
        foreach (j, src; card.retained.sourceNodes) {
            if (src >= maxNodes || (j && src <= card.retained.sourceNodes[j - 1])) return null;
            if (j) w.put(",");
            w.ordinal(src);
            if (!w.ok) return null;
        }
        w.put(`],"observedSourceNodes":[`);
        foreach (j, src; card.observed.sourceNodes) {
            if (src >= maxNodes || (j && src <= card.observed.sourceNodes[j - 1])) return null;
            if (j) w.put(",");
            w.ordinal(src);
            if (!w.ok) return null;
        }
        w.put(`],"retainedMarkdown":`);
        w.quote(cardMd);
        w.put("}");
    }
    w.put("]}");
    return w.ok ? w.bytes.idup : null;
}

unittest {
    import effects.html_tree : parseHtml;
    import effects.html_semantic_features : analyzeSemanticHtml;
    import effects.html_main_content_markdown : extractMainContentMarkdown;
    import effects.html_markdown : renderMarkdownFrom;
    import std.algorithm.searching : canFind;
    enum title="Local bridge repair schedule";
    enum canonical="https://news.example.test/bridge-repairs/";
    enum aurl="https://news.example.test/school-project/";
    enum burl="https://news.example.test/power-updates/";
    enum head="<link rel='canonical' href='"~canonical~"'>"~
        "<meta property='og:type' content='article'><meta property='og:title' content='"~title~"'>";
    enum p1="Editorial first. The local engineering committee audited the bridge and published the work plan. "~ 
        "The municipal archive contains the full timetable and details of restrictions during the construction. ";
    enum p2="Editorial second. The maintenance team will update inspection records each month and publish the revised "~ 
        "traffic plan. Residents can submit questions at the scheduled public meeting. ";
    enum body="<p>"~p1~p1~p1~"</p><p>"~p2~p2~p2~"</p>";
    string card(string href,string label,string prefix="",string suffix=""){
        return "<article>"~prefix~"<h3><a rel='bookmark' href='"~href~"'>"~label~"</a></h3>"~suffix~"</article>";
    }
    enum alabel="RELATED school construction update";
    enum blabel="RELATED municipal power outage update";
    auto first=card(aurl,alabel,
        "<a href='"~aurl~"' aria-hidden='true' tabindex='-1'><img src='school.png' alt='Thumbnail'></a>");
    auto second=card(burl,blabel);
    string page(string metadata,string headline,string cards){
        return "<html><head>"~metadata~"</head><body><article><header>"~headline~
            "</header><div class='entry-content'>"~body~"<div>"~cards~"</div>"~
            body~"</div></article></body></html>";
    }
    enum heading="<h1>"~title~"</h1>";
    auto good=parseHtml(cast(const(ubyte)[])page(head,heading,first~second));
    assert(good.isParsed);
    auto facts=analyzeSemanticHtml(good.tree);auto old=extractMainContentMarkdown(good.tree);
    assert(old.status==MainContentStatus.selected);
    auto legacy=selectedContentTreeWithSourceNodes(good.tree,old.node);
    assert(old.markdown.canFind(alabel)&&old.markdown.canFind(blabel),"fixture must expose old card pollution");
    auto now=detachNativeArticleCardsFromFacts(good.tree,facts,old.status,old.node);
    assert(now.cards.length==2&&now.primary.compatibilityFallback&&now.primary.kind==SemanticRegionKind.other);
    auto primary=renderMarkdownFrom(now.primary.tree,0);
    assert(primary.canFind("Editorial first")&&primary.canFind("Editorial second")&&
        !primary.canFind(alabel)&&!primary.canFind(blabel));
    bool[] seen=new bool[good.tree.nodes.length];
    foreach(o;now.primary.sourceNodes){assert(!seen[o]);seen[o]=true;}
    foreach(ref c;now.cards){
        assert(c.declaredHeadingHref==aurl||c.declaredHeadingHref==burl);
        assert(c.observed.sourceNodes.length&&validLegacyMap(good.tree,c.observed,c.sourceRoot));
        assert(c.observed.sourceNodes.length==facts.nodes[c.sourceRoot].subtreeEnd-c.sourceRoot);
        foreach(i,o;c.observed.sourceNodes)assert(o==c.sourceRoot+i);
        foreach(o;c.retained.sourceNodes){assert(!seen[o]);seen[o]=true;}
    }
    foreach(o;legacy.sourceNodes){assert(seen[o]);seen[o]=false;}
    foreach(used;seen)assert(!used);
    assert(now.cards[0].observed.tree.nodes.length>=now.cards[0].retained.tree.nodes.length);
    assert(!detachNativeArticleCardsFromFacts(good.tree,facts,old.status,old.node,[old.node]).cards.length);
    // A direct native-main sibling header may witness the sole outer
    // article. Pretty-print HTML whitespace must not alter its identity;
    // a generic page sibling or another main article cannot lend identity.
    string siblingPage(string header,string extra=""){
        return "<html><head>"~head~"</head><body><main>"~header~
            "<div><article><div class='entry-content'>"~body~first~second~
            body~"</div></article></div>"~extra~"</main></body></html>";
    }
    auto sibling=parseHtml(cast(const(ubyte)[])siblingPage(
        "<header><h1>\n\t Local bridge repair schedule\t\n</h1></header>"));
    assert(sibling.isParsed);
    auto sf=analyzeSemanticHtml(sibling.tree);auto sp=extractMainContentMarkdown(sibling.tree);
    assert(detachNativeArticleCardsFromFacts(sibling.tree,sf,sp.status,sp.node).cards.length==2);
    auto complementary=parseHtml(cast(const(ubyte)[])siblingPage(
        "<header><h1>"~title~"</h1></header>",
        "<aside><article><h2>Unrelated sidebar</h2><p>Complementary article.</p></article></aside>"));
    assert(complementary.isParsed);
    auto cf=analyzeSemanticHtml(complementary.tree);auto cp=extractMainContentMarkdown(complementary.tree);
    assert(detachNativeArticleCardsFromFacts(complementary.tree,cf,cp.status,cp.node).cards.length==2);
    foreach(badSibling;[
        siblingPage("<div><h1>"~title~"</h1></div>"),
        siblingPage("<header><h1 property='article:published_time'>"~title~"</h1></header>"),
        siblingPage("<header><h1>"~title~"</h1></header>","<article><h2>Other story</h2><p>Separate report.</p></article>"),
        siblingPage("<header><h1>"~title~"</h1></header>","<aside role='main'><article><h2>Other source</h2><p>Independent report.</p></article></aside>"),
        siblingPage("<header><h1>"~title~"</h1></header>","<header><h1>"~title~"</h1></header>")]){
        auto p=parseHtml(cast(const(ubyte)[])badSibling);assert(p.isParsed);
        auto f=analyzeSemanticHtml(p.tree);auto baseline=extractMainContentMarkdown(p.tree);
        assert(!detachNativeArticleCardsFromFacts(p.tree,f,baseline.status,baseline.node).cards.length);
    }
    auto withMetadata=parseHtml(cast(const(ubyte)[])page(head,heading,
        card(aurl,alabel,"","<span class='byline'>By <a href='/writer'>Editor</a></span>"~
            "<time datetime='2026-12-05T12:00:00Z'>December 5, 2026</time>")~second));
    assert(withMetadata.isParsed);
    auto mf=analyzeSemanticHtml(withMetadata.tree);auto mp=extractMainContentMarkdown(withMetadata.tree);
    assert(detachNativeArticleCardsFromFacts(withMetadata.tree,mf,mp.status,mp.node).cards.length==2);
    // A correct preserved projection is all-or-nothing. Unknown URL aliases,
    // another article identity, noncard textual content or presentation
    // ambiguity never justify source separation.
    foreach(bad;[
        page("",heading,first~second),
        page(head,"<h1>Different headline</h1>",first~second),
        page(head,"<h1 itemprop='author'>"~title~"</h1>",first~second),
        page(head,heading~heading,first~second),
        page(head~"<link rel='canonical' href='"~canonical~"'>",heading,first~second),
        page(head,heading,card(canonical,alabel)~second),
        page(head,heading,card(canonical[0..$-1],alabel)~second),
        page(head,heading,card(canonical~"?print=1",alabel)~second),
        page(head,heading,card("https://news.example.test/bridge-repairs/../other",alabel)~second),
        page(head,heading,card("https://other.example.test/school-project/",alabel)~second),
        page(head,heading,card(aurl,alabel)~card(aurl,blabel)),
        page(head,heading,"<article><h3><a rel='author' href='"~aurl~"'>"~alabel~"</a></h3></article>"~second),
        page(head,heading,"<article><h3><a rel='license' href='"~aurl~"'>"~alabel~"</a></h3></article>"~second),
        page(head,heading,"<article><h3><a rel='bookmark author' href='"~aurl~"'>"~alabel~"</a></h3></article>"~second),
        page(head,heading,"<article><h3><a rel='bookmark' download href='"~aurl~"'>"~alabel~"</a></h3></article>"~second),
        page(head,heading,card(aurl,alabel,"","<span>Substantive unlinked span report contains local facts and testimony.</span>")~second),
        page(head,heading,card(aurl,alabel,"","<span class='byline'>Substantive unlinked report disguised as a byline.</span>")~second),
        page(head,heading,card(aurl,alabel,"","<time datetime='nonsense'>Substantive unlinked report</time>")~second),
        page(head,heading,card(aurl,alabel,"","<time datetime='2026-12-05Tgarbage'>Substantive unlinked report</time>")~second),
        page(head,heading,card(aurl,alabel,"<p>Substantive independent report.</p>")~second),
        page(head,heading,card(aurl,alabel,"<div itemprop='author'>Foreign metadata</div>")~second),
        page(head,heading,card(aurl,alabel,"<div hidden>Unrelated hidden text</div>")~second),
        page(head,heading,card(aurl,alabel,"<a aria-hidden='true' tabindex='-1' href='"~burl~"'><img src='x'></a>")~second),
        page(head,heading,card(aurl,alabel,"<a aria-hidden='true' tabindex='-1' href='"~aurl~"'>Hidden substantive text<img src='x'></a>")~second),
        page(head,heading,"<div class='d-none d-md-block'>"~first~"</div>"~second),
        page(head,heading,"<dialog open>"~first~"</dialog>"~second),
        page(head,heading,"<article><h3 property='article:published_time'><a href='"~aurl~"'>"~alabel~"</a></h3></article>"~second)]){
        auto p=parseHtml(cast(const(ubyte)[])bad);
        assert(p.isParsed);
        auto f=analyzeSemanticHtml(p.tree);auto baseline=extractMainContentMarkdown(p.tree);
        auto r=detachNativeArticleCardsFromFacts(p.tree,f,baseline.status,baseline.node);
        assert(!r.cards.length,"unsafe card evidence must abstain atomically");
    }
}
