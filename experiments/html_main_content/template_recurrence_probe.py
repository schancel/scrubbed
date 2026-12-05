#!/usr/bin/env python3
"""Development-only feasibility audit of repeated publisher blocks; aggregate output only.

A lexical gold-overlap proxy, not a production parser or a block annotation.
Freeze profiles on same-domain training pages, then evaluate remaining pages.
Never run on the final reserve.
"""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
from pathlib import Path
import re
from lxml import html
from compare_corpus import words

BLOCKS = {"p", "li", "div", "span", "td", "th", "h1", "h2", "h3", "blockquote", "figcaption"}
CHROME = {"nav", "menu", "sidebar", "footer", "header", "advert", "promo", "share", "related", "cookie", "breadcrumb"}
KEEP = {"article", "main", "table", "blockquote", "figcaption", "pre", "code", "figure"}
SKIP = {"script", "style", "template", "head", "noscript"}
def blocks(path):
    tree = html.fromstring(path.read_bytes())
    for node in tree.iter():
        if not isinstance(node.tag,str) or node.tag not in BLOCKS: continue
        ancestors = list(node.iterancestors())
        ancestry = [node,*ancestors]
        if any(x.tag in SKIP for x in ancestry): continue
        if any(isinstance(x.tag,str) and x.tag in BLOCKS for x in node.iterdescendants()): continue
        text = " ".join(node.text_content().split())
        tokens = words(text)
        if sum(tokens.values()) < 4: continue
        density = sum(len(x.text_content()) for x in node.iterdescendants("a")) / max(1,len(text))
        if any(x.tag=="a" for x in ancestors): density=1
        classes=set(re.findall(r"[a-z]+"," ".join((x.get("class","")+" "+x.get("id","")+" "+str(x.tag)).lower() for x in ancestry)))
        protected=any(x.tag in KEEP for x in ancestry)
        # Exact repeated text is only an additional cue; structural path
        # avoids conflating a recurrent quote with a recurring navigation label.
        signature=hashlib.sha256(("/".join(str(x.tag) for x in ancestry[:6])+"\0"+text).encode()).digest()
        yield signature,tokens,not protected and bool(classes & CHROME),not protected and density>=.5,protected

def main():
    p=argparse.ArgumentParser()
    p.add_argument("manifests",nargs="+",type=Path)
    a=p.parse_args()
    domains=defaultdict(list)
    seen_html=set(); seen_urls=set(); manifest_hashes=[]
    stats=Counter()
    for manifest in sorted(a.manifests):
        manifest_hashes.append(hashlib.sha256(manifest.read_bytes()).hexdigest())
        rows=json.loads(manifest.read_text())
        if any(c["split"]!="dev" for c in rows): p.error("development only")
        for c in rows:
            domain=c.get("registrable_domain") or c.get("host")
            if not domain: continue
            digest=hashlib.sha256((manifest.parent/c["path"]).read_bytes()).hexdigest()
            url=c.get("url")
            if digest in seen_html or (url and url in seen_urls):
                stats["excluded_duplicate"]+=1
                continue
            seen_html.add(digest)
            if url: seen_urls.add(url)
            domains[domain].append((manifest.parent,c))
    for domain, pages in domains.items():
        if len(pages)<5: continue
        pages.sort(key=lambda r:r[1]["sha256"] if "sha256" in r[1] else r[1]["path"])
        train=pages[:max(3,len(pages)*2//3)]
        test=pages[len(train):]
        profile=Counter()
        for root,c in train:
            try: profile.update({b[0] for b in blocks(root/c["path"])})
            except (ValueError,html.etree.ParserError): stats["parse_error"]+=1
        stats["domains"]+=1;stats["train_pages"]+=len(train)
        for root,c in test:
            gold=words((root/c["gold"]).read_text())
            if not gold: continue
            stats["test_pages"]+=1
            try:
                for signature,tokens,chrome,linked,protected in blocks(root/c["path"]):
                    n=sum(tokens.values())
                    overlap=sum((tokens&gold).values())/n
                    label="content" if overlap>=.9 else "chrome" if overlap<=.1 else "ambiguous"
                    stats["blocks"]+=1;stats["reference_proxy:"+label]+=1
                    repeated=profile[signature]>=max(2,(len(train)+1)//2)
                    if repeated: stats["repeated:"+label]+=1
                    for rule,flag in (("semantic",chrome),("semantic_or_link",chrome or linked),
                                      ("repeated_alone",repeated),
                                      ("repeat_and_link_or_semantic",repeated and (chrome or linked)),
                                      ("semantic_or_repeated_link",chrome or (repeated and linked))):
                        if flag: stats[rule+":"+label]+=1
                    if repeated and protected: stats["protected_repeat:"+label]+=1
            except (ValueError,html.etree.ParserError): stats["parse_error"]+=1
    print(json.dumps({**stats,"manifest_sha256":sorted(manifest_hashes)},sort_keys=True))
if __name__=="__main__": main()
