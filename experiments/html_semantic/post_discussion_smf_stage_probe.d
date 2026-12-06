// Authored-only actual registered additional conventional discussion + native MinHash
// integration proof. No private inputs and no source-bearing output.
module experiments.html_semantic.post_discussion_smf_stage_probe;
import composition.compiler : compileJob;
import composition.job_executor : runCompiledJob;
import content.pieces : Content, ContentPiece;
import domain.document : Document, SourceLocator, OutputName;
import domain.document_metadata : StandardMetadataKey;
import effects.html_semantic_split_stage : semanticSplitKindV1;
import effects.similarity_signature_annotate_stage : similaritySignatureSectionIdV1,
    decodeSimilaritySignaturePayload;
import job.json : parseJobJson;
import stages.contract : StageDocument, EventKind;
import std.algorithm.searching : canFind;
import std.array : replace;
import std.conv : to;
import std.json : parseJSON;
import std.stdio : writeln;

string role(StageDocument d) {
    foreach (entry; d.metadata.extensionFields)
        if(entry.key==semanticSplitKindV1) return cast(string)entry.value;
    return null;
}
immutable(ubyte)[] section(StageDocument d,string id) {
    foreach(entry;d.metadata.structuredSections) if(entry.sectionId==id) return entry.payload;
    return null;
}
string row(string i, string body, string extra="") {
    enum base="https://example.test/index.php";
    return "<div class='windowbg'><div class='post_wrapper'><div class='poster'><h4><a href='"~base~
      "?action=profile;u="~i~"'>Reader "~i~"</a></h4><ul id='msg_"~i~"_extra_info'><li>Profile context.</li></ul></div>"~
      "<div class='postarea'><div class='flow_hidden'><div class='keyinfo'><h5 id='subject_"~i~"'><a href='"~
      base~"?topic=90.msg"~i~"#msg"~i~"'>Topic</a></h5><p>Displayed yesterday.</p></div></div>"~
      "<div class='post'><div class='inner' id='msg_"~i~"'>"~body~"</div></div></div>"~
      "<div class='moderatorbar'>"~extra~"</div></div></div>";
}

void probe(bool full) {
    auto source=Document(SourceLocator("synthetic","fixture","same-source"),OutputName("same-source.html"));
    auto run(string html,bool additional) {
        auto options="{\"annotate-source-metadata\":true,\"include-discussion-graph\":true,\"generalize-discussion\":true";
        if(full) foreach(flag;["owned-editorial","include-alternates","include-region-evidence","source-url-from-record-key",
            "include-source-identity","recover-fragmented-editorial","repair-source-table-headers","generalize-alternates",
            "reconcile-source-evidence","recover-unclassified-editorial","include-document-support",
            "include-primary-column-support","generalize-structured-alternates"])
            options~=",\""~flag~"\":true";
        options ~=(additional?",\"generalize-conventional-discussion\":true}":"}");
        auto job=parseJobJson("{\"version\":3,\"stages\":[{\"id\":\"ownership\",\"implementation\":\"html-ownership-split\",\"options\":"~
            options~",\"filters\":[]},{\"id\":\"native-minhash\",\"implementation\":\"similarity-signature-annotate\",\"options\":{},\"filters\":[]}]}");
        auto plan=compileJob(job);
        return runCompiledJob(StageDocument(source,new Content([ContentPiece.own(cast(const(ubyte)[])html)])),plan);
    }
    enum head="<html><head><title>Independent Municipal Investigation</title>"~
        "<meta name='author' content='Editorial Byline'>"~
        "<meta property='article:published_time' content='2026-03-01'></head>";
    enum prose="<h1>Independent Municipal Investigation</h1>"~
        "<p>The independently reported municipal investigation examined the public records, the committee minutes and all relevant testimony.</p>"~
        "<p>In the hearing, residents raised serious concerns about access to the public library and requested a response from the authorities.</p>"~
        "<p>The council's written response includes a timeline and a budget estimate for the planned restoration work over the following year.</p>"~
        "<p>The independent report compares those estimates with prior records and explains the context, disagreements and evidence for the findings.</p>";
    enum article="<article><div itemprop='articleBody'>"~prose~"</div></article>";
    string comment(string author,string content,string stamped) {
        return "<section class='comments'><h2>Reader response</h2><div id='reply' itemscope itemtype='https://schema.org/Comment'>"~
            "<span itemprop='author'>"~author~"</span><time itemprop='datePublished' datetime='"~stamped~"'>March</time>"~
            "<p itemprop='text'>"~content~"</p></div></section>";
    }
    auto typedA=head~"<body>"~article~comment("Reader One",
        "A reader describes an unrelated tram timetable and asks about evening access.","2026-03-02")~"</body></html>";
    auto typedB=head~"<body>"~article~comment("Reader Two",
        "A reader discusses a completely different bicycle route and neighborhood traffic.","2026-03-03")
        .replace("Reader response","Other reaction heading")~"</body></html>";
    auto first=run(typedA,true),second=run(typedB,true),old=run(typedA,false);
    assert(first.length==2 && second.length==2 && old.length==2);
    foreach(e;[first[0],first[1],second[0],second[1],old[0],old[1]])
        assert(e.kind==EventKind.emitted && e.isChild && e.parentId==source.id);
    auto initial=first[0].payload,mutated=second[0].payload,reference=old[0].payload;
    assert(role(initial)!="forum" && role(initial)!="discussion");
    assert(initial.content.copy==mutated.content.copy && initial.content.copy==reference.content.copy);
    auto sig=section(initial,similaritySignatureSectionIdV1);
    assert(sig.length && decodeSimilaritySignaturePayload(sig).hasKeys &&
        sig==section(mutated,similaritySignatureSectionIdV1) && sig==section(reference,similaritySignatureSectionIdV1));
    assert(section(first[1].payload,similaritySignatureSectionIdV1)!=
        section(second[1].payload,similaritySignatureSectionIdV1));
    foreach(key;[StandardMetadataKey.title,StandardMetadataKey.author,StandardMetadataKey.date])
        assert(initial.metadata.standardValue(key)==mutated.metadata.standardValue(key) &&
            initial.metadata.standardValue(key)==reference.metadata.standardValue(key));

    enum prefix="<body><a id='msg31'></a><div id='forumposts'><div class='cat_bar'><h3>Topic heading</h3></div>"~
        "<form id='quickModForm' method='post' action='https://example.test/index.php?action=quickmod2;topic=90.0'>";
    enum tail="<hr class='post_separator'></form></div></body></html>";
    enum attachment="<p>Source attachment caption.</p>";
    auto forum=prefix~row("31","An independently owned forum initiating message describes the question.",attachment)~
        "<hr class='post_separator'><a id='msg32'></a>"~
        row("32","The independently owned answer describes a different source and asks for more details.")~tail;
    auto valid=run(head~forum,true), priorForum=run(head~forum,false);
    assert(valid.length==1 && valid[0].kind==EventKind.emitted && role(valid[0].payload)=="forum");
    foreach(e;priorForum) assert(role(e.payload)!="forum");
    auto graph=section(valid[0].payload,"discussion-graph:v1");
    assert(graph.length);
    auto g=parseJSON(cast(string)graph);
    assert(g["vertices"].array.length==2);
    assert((cast(string)graph).canFind("Source attachment caption"));
    auto changed=run(head~forum.replace("The independently owned answer describes a different source and asks for more details.",
        "The second reader describes an elaborate railway excursion and comments on agricultural rainfall."),true);
    assert(changed.length==1 && role(changed[0].payload)=="forum");
    assert(section(valid[0].payload,similaritySignatureSectionIdV1)!=section(changed[0].payload,similaritySignatureSectionIdV1));
    foreach(outside;["<main>"~prose~"</main>","<div>"~prose~"</div>"]) {
        auto mixed=head~forum.replace("</body>",outside~"</body>");
        auto safe=run(mixed,true),prior=run(mixed,false);
        assert(safe.length==prior.length && safe.length!=0);
        bool foundIndependent;
        foreach(i,ref ev;safe) {
            assert(ev.kind==prior[i].kind && ev.kind==EventKind.emitted);
            auto p=ev.payload;
            assert(role(p)!="forum" && role(p)==role(prior[i].payload));
            assert(p.content.copy==prior[i].payload.content.copy &&
                section(p,similaritySignatureSectionIdV1)==section(prior[i].payload,similaritySignatureSectionIdV1));
            foundIndependent |= (cast(string)p.content.copy).canFind("independently reported municipal investigation");
        }
        assert(foundIndependent);
    }
    auto login=head~forum.replace("<a id='msg31'></a>",
        "<form id='guest_form' method='post' action='/login'><div class='info'>Independent visible login help or other substantive disclosure.</div></form><a id='msg31'></a>");
    auto loginOld=run(login,false),loginNew=run(login,true);
    assert(loginOld.length==loginNew.length && loginNew.length!=0);
    foreach(i,ref ev;loginNew) {
        assert(ev.kind==loginOld[i].kind);
        assert(role(ev.payload)!="forum" && ev.payload.content.copy==loginOld[i].payload.content.copy &&
            section(ev.payload,similaritySignatureSectionIdV1)==section(loginOld[i].payload,similaritySignatureSectionIdV1));
    }

}
void main() {
    probe(false);
    probe(true);
    writeln("{\"profiles\":2,\"typed_reader_mutation_native_signature\":true,\"new_conventional_forum_native_stage\":2,\"forum_reader_mutation_changes_signature\":true,\"disjoint_independent_primary_parity\":4,\"login_context_abstention_parity\":2}");
}
