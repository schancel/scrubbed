module effects.post_detached_card_probe;
import effects.html_nested_article_evidence : detachNativeArticleCardsFromFacts;
import effects.html_tree:parseHtml,defaultExtractHtmlBytes,HtmlTree,HtmlNode;
import effects.html_main_content_markdown:extractMainContentMarkdown;
import effects.html_main_content:selectedContentTreeWithSourceNodes,MainContentStatus,sectioningBlockTag;
import effects.html_semantic_features:analyzeSemanticHtml;
import effects.html_markdown:renderMarkdownFrom,MarkdownRenderOptions;
import std.stdio:File,writeln;
import std.json:JSONValue;
import std.conv:to;
void main(string[]args){
 auto buffer=new ubyte[defaultExtractHtmlBytes+1];
 foreach(path;args[2..$]){
  auto f=File(path,"rb");auto p=parseHtml(f.rawRead(buffer),"UTF-8","private",defaultExtractHtmlBytes);
  string text,status;bool selected;uint count;
  if(!p.isParsed)status=p.failure.reason.to!string;
  else{
   auto old=extractMainContentMarkdown(p.tree,MarkdownRenderOptions(preserveJoinControls:true));
   status=old.status.to!string;text=old.markdown;
   if(args[1]=="nested" && old.status==MainContentStatus.selected){
    auto facts=analyzeSemanticHtml(p.tree);
    auto evidence=detachNativeArticleCardsFromFacts(p.tree,facts,old.status,old.node);
    if(evidence.primary.sourceNodes.length){
     foreach(ref node;evidence.primary.tree.nodes)if(sectioningBlockTag(node.name))node.name="div";
     text=renderMarkdownFrom(evidence.primary.tree,0,MarkdownRenderOptions(preserveJoinControls:true));
     count=cast(uint)evidence.cards.length;selected=true;
    }
   }
  }
  writeln(JSONValue(["text":JSONValue(text),"selected":JSONValue(selected),"status":JSONValue(status),"nestedCount":JSONValue(count)]).toString);
 }
}
