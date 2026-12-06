// Private native tie-only diagnostic/prototype. Source text is consumed
// only by the offline approved-development evaluator.
module effects.post_equivalent_tie_probe;
import effects.html_tree:parseHtml,defaultExtractHtmlBytes;
import effects.html_main_content_markdown:extractMainContentMarkdown;
import effects.html_main_content:sectioningBlockTag;
import effects.html_editorial_clusters:selectEquivalentEditorialTieFromFacts,completeSelectedNativeListFromFacts;
import effects.html_semantic_features:analyzeSemanticHtml;
import effects.html_markdown:renderMarkdownFrom,MarkdownRenderOptions;
import std.stdio:File,writeln;
import std.json:JSONValue;
import std.conv:to;
void main(string[]args){
 auto buffer=new ubyte[defaultExtractHtmlBytes+1];
 foreach(path;args[2..$]){
  auto f=File(path,"rb");auto p=parseHtml(f.rawRead(buffer),"UTF-8","private",defaultExtractHtmlBytes);
  string text,status;bool selected;
  if(!p.isParsed)status=p.failure.reason.to!string;
  else{
   auto baseline=extractMainContentMarkdown(p.tree,MarkdownRenderOptions(preserveJoinControls:true));
   status=baseline.status.to!string;text=baseline.markdown;
   if(args[1]=="tie" || args[1]=="list"){
    auto facts=analyzeSemanticHtml(p.tree);
    auto candidate=args[1]=="tie"?selectEquivalentEditorialTieFromFacts(p.tree,facts,baseline.status,
      baseline.candidates,baseline.candidatesOverflow):completeSelectedNativeListFromFacts(p.tree,facts,baseline.status,baseline.node);
    if(candidate.sourceNodes.length){
     foreach(ref n;candidate.tree.nodes)if(sectioningBlockTag(n.name))n.name="div";
     text=renderMarkdownFrom(candidate.tree,0,MarkdownRenderOptions(preserveJoinControls:true));
     selected=true;
    }
   }
  }
  writeln(JSONValue(["text":JSONValue(text),"selected":JSONValue(selected),"status":JSONValue(status)]).toString);
 }
}
