# Semantic DOM features v1

Experimental, opt-in evidence only. Schema ID: `scrubbed.semantic-dom.v1`;
exactly 48 IEEE-754 float32 values. No host, URL, language identity, raw
text, tokens, source IDs, learned weights, or baseline-selector rerun.
No page score is an extraction authorization.

`analyzeSemanticHtml(tree)` returns `valid=false` and empty node facts
for inconsistent flattened parents/order/depth/bounds; a genuinely empty
valid tree has a finite all-zero vector. Parser limits are unchanged.
One exact-size contiguous array of 48-byte facts per node (up to 3 MiB at
65,536 nodes), 129-entry uint depth stack, and fixed 48-float result.
Forward traversal validates preorder and builds inherited context; reverse
traversal reduces subtrees and disjoint region proxies; final pass sets
sibling counts. No recursive subtree/ancestor scans or per-node objects.
The analysis borrows no parser buffers, and does not retain text slices.

## Node facts

Node IDs are original flat-tree integer indices; `semanticNoNode=uint.max`.
`subtreeEnd` is exclusive, `depth` zero-based, `elementChildCount`
direct element children and `siblingCount` other element siblings (zero
for text nodes). `ownTextBytes` is visible non-ASCII-whitespace UTF-8 byte
length for a text node, or sum of immediate text children for an element;
`visibleTextBytes`, `linkTextBytes` and `paragraphCount` are subtree
sums inclusive. ASCII space, tab, CR, LF, form feed are omitted from byte
counts; non-ASCII whitespace is not normalized. Counts are byte-based,
not token-based.

`hidden` and `inLink` propagate down. Hidden means head/script/style/template,
explicit hidden attribute, aria-hidden=true, or a literal standalone
display:none declaration; this is **not** CSS layout/visibility inference.
Link evidence means an anchor with href. All remaining flags are direct
observations. `nearestArticle` refers to nearest article/role article/
schema article/articleBody, `nearestDiscussion` and `nearestReply` to
nearest corresponding evidence node, including self. These are candidate
scope IDs, not proof of document/reply ownership.

Discussion/reply evidence: valid itemscope+http(s) schema.org
DiscussionForumPosting/Comment, or exact ASCII case-insensitive class/id
tokens (comments, discussion, comment-thread, discussion-thread,
forum-thread, replies; comment, comment-item, comment-entry, reply,
reply-item). Chrome: nav/footer, navigation/contentinfo/complementary
role, exact marker ad/ads/advertisement/advertising/related/recommendations/
sidebar/cookie-banner/cookie-consent-dialog. These can be false positives;
consumers must corroborate scopes and never strip legitimate editorial
content solely on them. Byline = author itemprop or exact author/byline
marker; timestamp = time or datePublished/dateModified itemprop.
Metadata = meta/script/link. No JSON-LD decoding in v1; typed microdata
and explicit OG article evidence only.

## Ordered page features

All counts are raw counts unless labelled log; log means natural log1p,
ratios are zero on empty denominator. Structural counts are visible
elements only except where stated; hidden means the propagated flag,
not computed layout. Evidence booleans are 0/1 (absent/observed), not
probabilities or separate unknown metadata claims.

| Index | Name | Definition |
|---:|---|---|
| 0 | logNodes | log1p(all nodes) |
| 1 | logElements | log1p(all elements) |
| 2 | logVisibleBytes | log1p(visible non-ASCII-whitespace UTF-8 bytes) |
| 3 | logParagraphs | log1p(visible p count) |
| 4 | logParagraphBytes | log1p(sum visible subtree bytes of visible p) |
| 5 | meanParagraphBytes | paragraph bytes / paragraph count |
| 6 | largestParagraphFraction | largest p bytes / summed p bytes |
| 7 | linkByteFraction | visible link bytes / visible bytes |
| 8 | visibleBytePerElement | visible bytes / all elements |
| 9 | maxDepth | maximum element depth (all elements) |
| 10 | meanDepth | mean element depth (all elements) |
| 11 | meanElementChildren | element parent-child edges / all elements |
| 12 | maxElementChildren | maximum immediate element-child count |
| 13 | repeatedSiblingFraction | adjacent same-tag element sibling repetitions / all elements |
| 14 | articleCount | visible article/role article/typed schema article elements |
| 15 | mainCount | visible main/role main elements |
| 16 | articleBodyCount | visible articleBody itemprop |
| 17 | articleTextFraction | disjoint visible text bytes with nearestArticle / all visible bytes |
| 18 | largestArticleFraction | largest article/ArticleBody subtree visible bytes / all visible bytes |
| 19 | headingCount | visible h1–h6 |
| 20 | h1Count | visible h1 |
| 21 | listCount | visible ul/ol |
| 22 | listItemCount | visible li |
| 23 | quoteCount | visible blockquote/q |
| 24 | codeCount | visible code/pre |
| 25 | preCount | visible pre |
| 26 | tableCount | visible table |
| 27 | tableRowCount | visible tr |
| 28 | definitionCount | visible dl |
| 29 | discussionCount | visible discussion evidence elements |
| 30 | replyCount | visible reply evidence elements |
| 31 | discussionTextFraction | disjoint visible bytes with nearestDiscussion / all visible bytes |
| 32 | bylineCount | visible byline evidence |
| 33 | timestampCount | visible timestamp evidence |
| 34 | navCount | visible navigation evidence |
| 35 | chromeCount | visible chrome evidence |
| 36 | formCount | visible form |
| 37 | controlCount | visible button/input/select/textarea |
| 38 | hiddenElementFraction | hidden elements / all elements |
| 39 | anchorCount | visible a (including without href) |
| 40 | imageCount | visible img |
| 41 | ogArticleEvidence | meta property=og:type content=article, including hidden head |
| 42 | schemaArticleEvidence | recognized typed schema Article evidence including hidden |
| 43 | schemaDiscussionEvidence | typed DiscussionForumPosting evidence including hidden |
| 44 | explicitLanguage | html lang/xml:lang plausible ASCII subtag syntax; no language value |
| 45 | logLargestProseRegionBytes | log1p(largest disjoint proxy region visible bytes) |
| 46 | secondProseRegionFraction | second-largest / largest proxy region bytes |
| 47 | proseRegionCount | number of disjoint proxy regions |

Proxy region: visible non-chrome article/articleBody/main/div/section/td,
>=2 visible paragraphs, >=200 visible bytes, <=25% link bytes, no qualifying
descendant; deepest qualifying roots are disjoint. This is a structural
classifier feature, not selection score or document independence proof.
Nested malformed paragraph sums may overlap; parser-normalized p tags
generally do not nest. No page-label inference in this module.

## Native feature probe

Build from repository root; use existing Lexbor archive path:

```sh
ldc2 -O3 -release -Isource experiments/html_semantic/feature_probe.d \
  source/effects/{html_semantic_features,html_tree_walk,html_tree,lexbor_ffi}.d \
  source/text/decoding.d .dub/lexbor/liblexbor_static.a -of=feature-probe
./feature-probe first.html second.html
```

One ordered JSONL record per path, schema/status plus 48 finite features on
success; no input paths or article/discussion contents written. UTF-8 input
and existing default HTML byte limit (1 MiB). Training uses the identical
native feature extractor and records failures separately rather than
inventing zero observations. No reserved final files used during development.
