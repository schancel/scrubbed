#!/usr/bin/env python3
"""Source-anchored private multilingual article annotations; invokes no extractor.

Input is a frozen capture inventory (each page fetched after explicit publisher
license and robots checks). Output source bytes, labels and provenance are private.
Selection is publisher-family based, not by extractor outcome. Source localization
rules are annotation aids, never runtime extraction rules.
"""
from collections import Counter
from pathlib import Path
import argparse,json,os,pickle,re
from lxml import html
from corpus_manifest import sha
from corpus_reserve import (add_raw_identity,admit,domain_of,family_proxy,ref_digest)
from corpus_verify import verify

def cls(token):
    return f'contains(concat(" ", normalize-space(@class), " "), " {token} ")'

def normalized(text):
    return ' '.join(text.split())

def one(root, xpath):
    nodes=root.xpath(xpath)
    return nodes[0] if len(nodes)==1 else None

def node_text(n):
    return normalized(' '.join(n.itertext())) if n is not None else None

def meta(root,key,prop='property'):
    fields={normalized(v) for v in root.xpath(f'//meta[@{prop}="{key}"]/@content') if v.strip()}
    return fields.pop() if len(fields)==1 else None

def source_roots(r,root):
    """Return source editorial roots plus optional explicit visible dateline."""
    host=r['host']; date=None
    if 'wikinews.org' in host:
        if not any(re.search(r'\bns-0\b',c) for c in root.xpath('//body/@class')):
            raise ValueError('not-main-namespace')
        if not root.xpath('//li[@id="footer-info-copyright"]//a[contains(@href,"creativecommons.org/licenses/")]'):
            # Some editions put the license in the copyright footer alt badge.
            if not root.xpath('//footer//a[contains(@href,"creativecommons.org/licenses/")]'):
                raise ValueError('license-not-visible')
        pars=one(root,f'//*[@id="mw-content-text"]/*[{cls("mw-parser-output")}]')
        if pars is None:raise ValueError('unknown-wiki-owner')
        roots=[]
        for sec in pars.xpath('./section'):
            head=next((node_text(x) for x in sec.xpath('./div[contains(@class,"mw-heading")]/*[self::h2 or self::h3]|./h2|./h3')),None)
            if head and normalized(head) in {'منابع','المصادر','مصادر','مراجع','Источники','Источник','消息來源','消息来源','来源','來源','参考资料','參考資料','资料来源','資料來源','更多资讯','更多資訊'}:break
            for n in sec:
                if not isinstance(n.tag,str):continue
                c=n.get('class','')
                if n.tag in ('meta','link','span','style','script') or any(x in c.split() for x in ('infobox','metadata','noprint','noteTA','mw-empty-elt','toc','mw-references-wrap','references-small')):continue
                if n.tag=='div':
                    # Headings, quote containers and visible content only. Style
                    # wrappers carrying navigation or date are excluded.
                    if 'mw-heading' not in c and not n.xpath('.//p|.//blockquote|.//figure|.//ul|.//ol|.//dl|.//table'):
                        continue
                if not roots and n.tag=='p':
                    t=node_text(n)
                    if t and (len(t)<100 and (re.search(r'\d{4}|[۰-۹]{4}|[٠-٩]{4}',t) and (n.xpath('.//b|.//strong') or ('日讯】' in t) or ('года' in t) or (r['language'] in ('fa','ar') and len(t.split())<14)))):
                        date=t
                        continue
                if n.tag in ('p','blockquote','ul','ol','dl','table','figure','pre','div','h2','h3','h4') and (node_text(n) or n.xpath('.//img')):
                    roots.append(n)
        if not roots:raise ValueError('unknown-wiki-body')
        return roots,date
    if host=='www.mehrnews.com':
        # Persian original edition explicitly carries article footer CC BY 4.0;
        # Arabic edition's conflicting rights notice is deliberately excluded.
        if not root.xpath('//footer[contains(.,"Creative Commons Attribution 4.0 International License")]'):raise ValueError('license-not-visible')
        body=one(root,'//article//*['+cls('item-text')+']')
        if body is None:raise ValueError('unknown-mehr-owner')
        return [body],None
    if host=='www.scidev.net':
        # Dedicated post-content excludes separately hidden republishing popup.
        roots=root.xpath('//*['+cls('fl-module-fl-post-content')+']/*['+cls('fl-module-content')+']')
        roots=[n for n in roots if not any(a in roots for a in n.iterancestors())]
        if len(roots)!=1:raise ValueError('unknown-scidev-owner')
        b=one(root,'//*['+cls('date')+' and '+cls('fl-module-heading')+']')
        return roots,node_text(b)
    if host=='groundup.org.za':
        # The article-specific rights block, not the generic site footer, must
        # explicitly carry the old CC BY-ND license.
        if not root.xpath('//*[@id="article_copyright"]//a[contains(@href,"creativecommons.org/licenses/by-nd/4.0")]'):raise ValueError('license-not-visible')
        body=one(root,'//*[@id="article_body"]')
        if body is None:raise ValueError('unknown-groundup-owner')
        return [body],None
    if host=='meduza.io':
        if not root.xpath('//*[self::p or self::blockquote][contains(.,"Creative Commons CC")]'):raise ValueError('license-not-visible')
        body=one(root,'//*['+cls('GeneralMaterial-module-article')+']')
        if body is not None:return [body],None
        body=one(root,'//*['+cls('CardMaterial-module-content')+']')
        if body is None:raise ValueError('unknown-meduza-owner')
        # Explicit card owners; omit standalone licensing/reminder and author
        # cards (not editorial content). Editorial questions remain headings.
        cards=[c for c in body if isinstance(c.tag,str) and 'CardMaterial-module-card' in c.get('class','').split() and 'Creative Commons CC' not in c.text_content() and c.xpath('.//p|.//ul|.//ol')]
        if not cards:raise ValueError('empty-meduza-cards')
        return cards,None
    if host=='www.radiozamaneh.com':
        # Private local research only; source policy permits original text
        # non-commercial reuse. Body's explicit direct units exclude promoted
        # slots, adjacent posts, series panels, share controls and embeds.
        body=one(root,'//main/article//*['+cls('post__content')+']/*['+cls('blocks')+']')
        if body is None:raise ValueError('unknown-zamaneh-owner')
        roots=[n for n in body if isinstance(n.tag,str) and n.tag not in ('article','aside') and
               'blocks__unit' in n.get('class','').split() and 'embed-handler__parent' not in n.get('class','').split()]
        if not roots:raise ValueError('empty-zamaneh-owner')
        return roots,None
    raise ValueError('unknown-family')

BLOCKS={'p','h1','h2','h3','h4','h5','h6','li','dt','dd','blockquote','pre','figcaption','th','td'}
SKIP={'script','style','noscript','template','audio','video','svg','button','form','iframe'}
def hidden(n):
    return (n.tag in SKIP or n.get('hidden') is not None or n.get('aria-hidden')=='true' or
            re.search(r'(?:display\s*:\s*none|visibility\s*:\s*hidden)',n.get('style',''),re.I) or
            {'mfp-hide','mw-editsection','reference','mw-ref','mw-cite-backlink','mw-empty-elt','article__copyright','infobox','noprint','reference-text','related','social-share'} & set(n.get('class','').split()))
def visible_blocks(n):
    """Source transcription in document order, with nested blocks by structure."""
    buf=[];out=[]
    def flush():
        text=normalized(''.join(buf));buf.clear()
        if text:out.append(text)
    def walk(node):
        if not isinstance(node.tag,str) or hidden(node):return
        boundary=node.tag in BLOCKS or node.tag in ('div','section','ul','ol','dl','tr','table','figure')
        if boundary:flush()
        if node.text:buf.append(node.text)
        for c in node:
            walk(c)
            if c.tail:buf.append(c.tail)
        if boundary:flush()
    walk(n);flush()
    return out

STRUCT={'p':'paragraph','blockquote':'quote','li':'list_item','table':'table','tr':'table_row','img':'image','pre':'code','figcaption':'caption'}
def structure(roots):
    out=[];seen=set()
    for root in roots:
        for n in root.iter():
            if n in seen or not isinstance(n.tag,str):continue
            seen.add(n)
            if any(hidden(a) for a in [n,*n.iterancestors()]):continue
            role='heading' if re.fullmatch(r'h[1-6]',n.tag) else STRUCT.get(n.tag)
            if n.tag=='p' and ('caption' in n.get('class','').split()):role='caption'
            if not role:continue
            row={'role':role,'xpath':n.getroottree().getpath(n)}
            labels=visible_blocks(n)
            if labels:row['text']=' '.join(labels)
            if role=='image':row.update(src=n.get('src'),alt=n.get('alt'))
            if role=='table':
                row['rows']=[[
                    {'text':' '.join(visible_blocks(c)),'tag':c.tag,'rowspan':c.get('rowspan','1'),'colspan':c.get('colspan','1')}
                    for c in r.xpath('./th|./td')]
                    for r in n.xpath('./tr|./thead/tr|./tbody/tr|./tfoot/tr')]
            out.append(row)
    return out

def annotate(r,raw):
    root=html.fromstring(raw,parser=html.HTMLParser(encoding='utf-8',no_network=True))
    if root.xpath('//*[contains(@class,"paywall") and contains(@class,"active")]'):raise ValueError('restricted')
    roots,visible_date=source_roots(r,root)
    parts=[]
    for n in roots:parts.extend(visible_blocks(n))
    gold='\n\n'.join(parts)
    if len(gold)<100 or len(parts)<2:raise ValueError('insufficient-editorial-label')
    host=r['host']
    title=node_text(one(root,'//h1'))
    if not title:raise ValueError('unknown-title')
    author=meta(root,'author','name')
    if host=='www.scidev.net':
        byline=node_text(one(root,'//*['+cls('heading-link')+']'))
        if byline and re.match(r'^(كتب|كتبت|بقلم)\s*:',byline):
            author=normalized(byline.split(':',1)[1])
    if host=='www.radiozamaneh.com':
        byline=node_text(one(root,'//main/article//*['+cls('post__author')+']'))
        if byline:author=byline
    # Published and modified source metadata kept separate; no synthetic date
    # conversion or invented byline. Explicit visible literal dates retain their
    # calendar/timezone rather than forcing a guessed Gregorian interpretation.
    date=meta(root,'article:published_time') or visible_date
    modified=meta(root,'article:modified_time')
    canonical=one(root,'//link[@rel="canonical"]')
    metadata={'title':title,'author':author,'publish_date':date,'modified_date':modified,
              'canonical_url':canonical.get('href') if canonical is not None else None,
              'site_name':meta(root,'og:site_name')}
    paths=[n.getroottree().getpath(n) for n in roots]
    row=dict(r, dataset='fresh-source-dom-multilingual',dataset_id=sha(r['url'].encode())[:20],page_type='article',metadata=metadata,
             source_xpaths=paths,structure_gold=structure(roots),metadata_provenance={
                'title':'unique visible h1','author':'explicit source author meta or named byline; unknown otherwise',
                'publish_date':'explicit article:published_time or local visible dateline',
                'modified_date':'explicit article:modified_time','canonical_url':'unique link rel canonical',
                'site_name':'explicit og:site_name'},
             label_basis='independent source-owned DOM region, no extractor output')
    return row,gold

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('raw',type=Path);p.add_argument('history',type=Path)
    p.add_argument('output_prefix',type=Path);p.add_argument('capture_manifests',nargs='+',type=Path)
    a=p.parse_args();os.umask(0o077)
    if a.output_prefix.resolve().is_relative_to(Path(__file__).resolve().parents[2]):p.error('private output must be external')
    old=pickle.load(a.history.open('rb')) # trusted locally generated exclusion object
    rejected=Counter();stream={'dev':[],'validation':[],'final':[]};seen=set()
    for manifest in a.capture_manifests:
        for row in json.loads(manifest.read_bytes()):
            if row['url'] in seen:continue
            seen.add(row['url'])
            try:
                raw=(a.raw/row['raw']).read_bytes()
                row,gold=annotate(row,raw)
                stream[row['partition']].append((row,raw,gold))
            except ValueError as exc:
                rejected[(row['host'],str(exc))]+=1
    families={}
    report={}
    for part in ('dev','validation','final'):
        target=Path(str(a.output_prefix)+'-'+part);target.mkdir(parents=True,exist_ok=False,mode=0o700)
        # Enforce publisher-family disjointness before article admission.
        for row,_,_ in stream[part]:
            f=row['publisher_family']
            if f in families and families[f]!=part:raise ValueError('publisher family leakage')
            families[f]=part
        admitted,rejections=admit(old,stream[part],target)
        for row in admitted:
            row.update(partition=part,split='heldout' if part=='final' else part,
                       source_license=row['rights'],label_basis='independently annotated source DOM')
            # Record private source location only for deletion support. Source
            # HTML and reference are copied into private split before seal.
            row['source_capture_path']=str((a.raw/row.pop('raw')).resolve())
            row['source_revision']='immutable locally captured bytes SHA-256'
            page=html.fromstring((target/row['path']).read_bytes(),parser=html.HTMLParser(encoding='utf-8',no_network=True))
            if 'wikinews.org' in row['host']:
                footer=page.xpath('//li[@id="footer-info-copyright"]//a[contains(@href,"creativecommons.org/licenses/")]/@href | //footer//a[contains(@href,"creativecommons.org/licenses/")]/@href')
                row['source_license']='Text license explicitly linked from source copyright footer: '+', '.join(sorted(set(footer)))
                row['rights']=row['source_license']
                row['robots_sha256']=sha((a.raw/(row['host']+'.robots')).read_bytes())
            add_raw_identity(old,row['url'],row['registrable_domain'],(target/row['path']).read_bytes(),(target/row['gold']).read_text())
        raw=json.dumps(admitted,ensure_ascii=False,sort_keys=True,separators=(',',':')).encode()
        (target/'manifest.json').write_bytes(raw)
        report[part]={'manifest_sha256':sha(raw),'rows':len(admitted),'languages':dict(Counter(r['language'] for r in admitted)),
                      'domains':len({r['registrable_domain'] for r in admitted}),'publisher_families':len({r['publisher_family'] for r in admitted}),
                      'metadata':dict(Counter(k for r in admitted for k,v in r['metadata'].items() if v)),
                      'structure':dict(Counter(s['role'] for r in admitted for s in r['structure_gold'])),
                      'rejected_dedup':rejections,'extraction':'not run'}
        if part=='final' and admitted:report[part]['sealed_verification']=verify(target/'manifest.json',sha(raw))
    report['rejected_annotation']={str(k):v for k,v in rejected.items()}
    print(json.dumps(report,indent=2,ensure_ascii=False))

if __name__=='__main__':main()
