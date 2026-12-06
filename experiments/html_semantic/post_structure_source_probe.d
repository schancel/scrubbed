// Private source-only structural diagnostic. This is not a selected-output
// extractor or an independent gold labeler. Consumer emits aggregates only.
module effects.post_structure_source_probe;
import effects.html_tree : parseHtml, HtmlNodeKind, defaultExtractHtmlBytes;
import effects.html_semantic_features : analyzeSemanticHtml, SemanticNodeFlag;
import effects.html_tree_walk : attribute;
import std.stdio : File, writeln;
import std.json : JSONValue;

private enum none=size_t.max;

void main(string[] args) {
    auto buffer=new ubyte[defaultExtractHtmlBytes+1];
    foreach (path;args[1..$]) {
        auto parsed=parseHtml(File(path,"rb").rawRead(buffer),"UTF-8","private-structure-diagnostic",defaultExtractHtmlBytes);
        JSONValue[] tables;
        if (parsed.isParsed) {
            const ref tree=parsed.tree;
            const facts=analyzeSemanticHtml(tree);
            if (!facts.valid) { writeln("[]"); continue; }
            auto nearTable=new size_t[tree.nodes.length];
            size_t[string] ids;
            foreach (i,ref const node;tree.nodes) {
                nearTable[i]=node.name=="table"?i:(node.parentIndex==none?none:nearTable[node.parentIndex]);
                auto id=attribute(node,"id");
                if (node.kind!=HtmlNodeKind.element || !id.length) continue;
                auto old=id in ids;
                if (old !is null) *old=none;
                else ids[id]=i;
            }
            size_t findId(string id) {
                auto found=id in ids;
                return found is null?none:*found;
            }
            size_t roleAncestor(size_t i,string wanted) {
                for (size_t j=i;j!=none;j=tree.nodes[j].parentIndex)
                    if (attribute(tree.nodes[j],"role")==wanted) return j;
                return none;
            }
            // This is only a source state candidate for independently
            // curated development diagnostics, not authority to reveal a panel.
            string panelState(size_t table) {
                auto panel=roleAncestor(tree.nodes[table].parentIndex,"tabpanel");
                if (panel==none) return "none";
                auto panelId=attribute(tree.nodes[panel],"id");
                auto tab=findId(attribute(tree.nodes[panel],"aria-labelledby"));
                if (!panelId.length || findId(panelId)!=panel || tab==none ||
                        attribute(tree.nodes[tab],"role")!="tab" ||
                        attribute(tree.nodes[tab],"aria-controls")!=panelId)
                    return "ambiguous";
                auto tablist=roleAncestor(tree.nodes[tab].parentIndex,"tablist");
                if (tablist==none) return "ambiguous";
                uint selected, count;
                foreach (i;tablist+1 .. facts.nodes[tablist].subtreeEnd) {
                    if (attribute(tree.nodes[i],"role")!="tab" ||
                            roleAncestor(tree.nodes[i].parentIndex,"tablist")!=tablist) continue;
                    auto state=attribute(tree.nodes[i],"aria-selected");
                    if (state!="true" && state!="false") return "ambiguous";
                    auto target=findId(attribute(tree.nodes[i],"aria-controls"));
                    auto tid=attribute(tree.nodes[i],"id");
                    if (target==none || findId(tid)!=i || attribute(tree.nodes[target],"role")!="tabpanel" ||
                            attribute(tree.nodes[target],"aria-labelledby")!=tid) return "ambiguous";
                    selected += state=="true";
                    ++count;
                }
                if (selected!=1 || count<2) return "ambiguous";
                if (attribute(tree.nodes[tab],"aria-selected")=="false") return "inactive";
                return facts.nodes[panel].has(SemanticNodeFlag.hidden)?"contradictory":"declared-active";
            }
            string scopeKind(string scopeValue) {
                if (!scopeValue.length) return "absent";
                foreach (v;["row","col","rowgroup","colgroup"]) if (scopeValue==v) return v;
                return "invalid";
            }
            foreach (i,ref const node;tree.nodes) if (node.name=="table") {
                JSONValue tab=JSONValue(["node":JSONValue(i),"hidden":JSONValue(facts.nodes[i].has(SemanticNodeFlag.hidden)),
                    "panelState":JSONValue(panelState(i))]);
                JSONValue[] cells;
                foreach (j;i+1..facts.nodes[i].subtreeEnd) {
                    const ref c=tree.nodes[j];
                    if (nearTable[j]!=i || (c.name!="th" && c.name!="td")) continue;
                    auto row=c.parentIndex;
                    auto group=row==none?none:tree.nodes[row].parentIndex;
                    string groupTag=group==none?"unknown":tree.nodes[group].name;
                    if (groupTag!="thead" && groupTag!="tbody" && groupTag!="tfoot" && groupTag!="table") groupTag="unknown";
                    JSONValue cell=JSONValue(["tag":JSONValue(c.name),"node":JSONValue(j),
                        "scope":JSONValue(scopeKind(attribute(c,"scope"))),
                        "singleSlot":JSONValue((!attribute(c,"rowspan").length||attribute(c,"rowspan")=="1")&&
                            (!attribute(c,"colspan").length||attribute(c,"colspan")=="1")),
                        "hasId":JSONValue(attribute(c,"id").length>0),"hasHeaders":JSONValue(attribute(c,"headers").length>0),
                        "sourceGroup":JSONValue(groupTag),"hidden":JSONValue(facts.nodes[j].has(SemanticNodeFlag.hidden)),
                        "hasText":JSONValue(facts.nodes[j].visibleTextBytes>0)]);
                    cells~=cell;
                }
                tab["cells"]=JSONValue(cells);
                tables~=tab;
            }
        }
        writeln(JSONValue(tables).toString);
    }
}
