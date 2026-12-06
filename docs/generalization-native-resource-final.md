## Exact integrated native resource campaign

Frozen candidate `b34b951037d4b382ec0486130d827344b183014a`; previous evidence runtime `5eb24db6abfe59112c043c47b4f8d6ea3fa6ca49`; sequential reference `c8be4df03e4064805eea87a62df5916d1b2da1fd`.
Enabled evaluation mask 511; 46 hash-verified development-only inputs, size buckets {'medium': 32, 'small': 14}.
Ordinary actual stage latency; throughput includes deterministic event verification; process peak RSS includes full runtime.
Matched same-block ratios are medians across complete balanced rotations; absolute wall latency may reflect other host work.
Prior-option whole event parity: PASS (same-stage emitted/failed identities).

### core

Timed attempts: ordinary 23,000; counted 23,000.

| Mode | p50 ms 1/4 | p95 ms 1/4 | docs/s 1/4 | Peak RSS MiB 1/4 | Native parses/attempt | GC bytes/doc 1/4 | GC alloc req/doc 1/4 |
|---|---:|---:|---:|---:|---:|---:|---:|
| prior-pipeline | 4.636/6.403 | 9.280/11.467 | 213/625 | 52.2/75.6 | 1.870 | 2562022/2749057 | 9566.3/9569.7 |
| reference-fused | 2.898/4.091 | 5.540/7.437 | 347/949 | 52.9/71.6 | 0.935 | 1654583/1761235 | 5690.4/5692.7 |
| candidate-fused | 2.691/4.408 | 5.292/7.965 | 342/904 | 52.7/70.9 | 0.935 | 1652535/1754601 | 5690.4/5692.6 |
| reference-full | 3.094/4.588 | 6.388/9.496 | 286/776 | 50.8/69.9 | 0.935 | 2070260/2212473 | 6460.0/6464.3 |
| candidate-old-full | 3.144/4.807 | 6.845/9.244 | 282/781 | 52.5/70.8 | 0.935 | 2042446/2176457 | 6428.6/6433.2 |
| candidate-generalized | 3.925/6.599 | 8.609/12.424 | 234/604 | 52.1/70.7 | 0.935 | 2666274/2847700 | 7722.5/7729.1 |
| prior-source-pipeline | 4.530/6.483 | 8.454/11.546 | 216/619 | 53.2/74.0 | 1.870 | 2568907/2757880 | 9577.0/9580.6 |
| reference-full-source | 3.188/4.689 | 6.665/9.637 | 289/761 | 51.0/71.0 | 0.935 | 2085278/2214302 | 6470.8/6475.8 |
| candidate-old-source | 2.968/4.673 | 6.430/9.782 | 296/769 | 52.3/70.3 | 0.935 | 2047937/2184018 | 6439.3/6443.6 |
| candidate-generalized-source | 3.900/6.583 | 7.609/13.049 | 254/586 | 51.2/69.7 | 0.935 | 2677757/2862755 | 7736.6/7743.3 |

Output and allocator normalization (one-worker medians; native requests/bytes are from separate counted binary):

| Mode | Emitted / quarantined / rejected | Output bytes/attempt | Native alloc requests/attempt | Native realloc requests/attempt | Native requested bytes/attempt | Ordinary GC cycles 1/4 |
|---|---:|---:|---:|---:|---:|---:|
| prior-pipeline | 42/4/0 | 6412 | 317.7 | 1.5 | 3179621 | 6/16 |
| reference-fused | 42/4/0 | 6412 | 158.8 | 0.7 | 1589810 | 4/12 |
| candidate-fused | 42/4/0 | 6412 | 158.8 | 0.7 | 1589810 | 4/11 |
| reference-full | 42/4/0 | 6432 | 158.8 | 0.7 | 1589810 | 5/14 |
| candidate-old-full | 42/4/0 | 6432 | 158.8 | 0.7 | 1589810 | 5/15 |
| candidate-generalized | 43/3/0 | 9078 | 158.8 | 0.7 | 1589810 | 6/18 |
| prior-source-pipeline | 42/4/0 | 6421 | 317.7 | 1.5 | 3179621 | 6/16 |
| reference-full-source | 42/4/0 | 6441 | 158.8 | 0.7 | 1589810 | 5/13 |
| candidate-old-source | 42/4/0 | 6441 | 158.8 | 0.7 | 1589810 | 5/14 |
| candidate-generalized-source | 43/3/0 | 9104 | 158.8 | 0.7 | 1589810 | 6/19 |

| Candidate/reference | Matched p95 ratio 1/4 | Throughput ratio 1/4 | RSS ratio 1/4 | Stage GC bytes/doc ratio 1/4 | Content/metadata/failed parity |
|---|---:|---:|---:|---:|---|
| reference-fused/prior-pipeline | 0.588/0.661 | 1.699/1.526 | 1.012/0.952 | 0.647/0.641 | yes / yes / no |
| candidate-fused/reference-fused | 1.079/1.013 | 0.987/0.975 | 0.998/0.987 | 0.999/0.999 | yes / yes / yes |
| candidate-old-full/reference-full | 1.033/0.967 | 0.975/1.018 | 1.033/1.003 | 0.987/0.986 | yes / yes / yes |
| candidate-generalized/candidate-old-full | 1.302/1.254 | 0.823/0.796 | 1.004/1.013 | 1.305/1.310 | no / no / no |
| candidate-generalized/reference-full | 1.261/1.149 | 0.839/0.819 | 1.023/1.005 | 1.288/1.293 | no / no / no |
| candidate-generalized/prior-pipeline | 0.905/1.029 | 1.150/1.002 | 0.999/0.921 | 1.041/1.038 | no / no / no |
| candidate-old-source/reference-full-source | 1.099/1.035 | 1.003/1.005 | 1.029/1.000 | 0.982/0.985 | yes / yes / yes |
| candidate-generalized-source/candidate-old-source | 1.222/1.428 | 0.811/0.722 | 0.981/0.986 | 1.308/1.310 | no / no / no |
| candidate-generalized-source/reference-full-source | 1.087/1.415 | 0.867/0.737 | 1.020/0.969 | 1.284/1.290 | no / no / no |
| candidate-generalized-source/prior-source-pipeline | 0.912/1.168 | 1.127/0.933 | 0.962/0.937 | 1.042/1.038 | no / no / no |

Stage latency by parser-visible size (p50/p95 ms, one-worker; same cohort per mode):

| Mode | medium | small |
|---|---:|---:|
| prior-pipeline | 6.126/9.459 | 1.532/4.796 |
| reference-fused | 3.683/5.703 | 1.056/2.712 |
| candidate-fused | 3.648/5.864 | 1.019/2.369 |
| reference-full | 4.390/6.792 | 1.185/2.716 |
| candidate-old-full | 4.426/7.147 | 1.124/2.575 |
| candidate-generalized | 4.761/8.937 | 1.532/3.822 |
| prior-source-pipeline | 5.839/9.339 | 1.504/3.562 |
| reference-full-source | 4.366/6.797 | 1.165/2.465 |
| candidate-old-source | 4.368/6.636 | 1.189/2.968 |
| candidate-generalized-source | 4.703/8.304 | 1.528/3.814 |

### editorial-structure

Timed attempts: ordinary 11,270; counted 11,270.

| Mode | p50 ms 1/4 | p95 ms 1/4 | docs/s 1/4 | Peak RSS MiB 1/4 | Native parses/attempt | GC bytes/doc 1/4 | GC alloc req/doc 1/4 |
|---|---:|---:|---:|---:|---:|---:|---:|
| base-editorial | 2.397/4.465 | 4.913/9.259 | 377/847 | 33.4/62.8 | 0.935 | 1855901/1978381 | 4427.9/4432.0 |
| fragmented | 2.583/4.439 | 5.451/10.364 | 357/718 | 52.2/62.2 | 0.935 | 1884652/1992728 | 4433.9/4438.2 |
| unclassified | 3.024/5.000 | 5.324/13.241 | 340/666 | 34.3/61.3 | 0.935 | 2027765/2106546 | 4493.8/4498.1 |
| base-owned-region | 2.628/4.663 | 5.355/12.822 | 337/674 | 50.8/68.1 | 0.935 | 1898208/2011026 | 4470.2/4474.8 |
| table-headers | 2.658/4.497 | 5.374/11.153 | 342/665 | 51.8/71.0 | 0.935 | 1900434/2015456 | 4471.3/4476.0 |
| document-support | 2.433/4.547 | 5.060/9.595 | 362/729 | 51.1/69.0 | 0.935 | 1912546/2020466 | 4471.8/4476.5 |
| primary-column-support | 2.463/4.814 | 5.093/10.945 | 359/745 | 52.1/69.4 | 0.935 | 1908130/2036041 | 4487.5/4492.0 |

Output and allocator normalization (one-worker medians; native requests/bytes are from separate counted binary):

| Mode | Emitted / quarantined / rejected | Output bytes/attempt | Native alloc requests/attempt | Native realloc requests/attempt | Native requested bytes/attempt | Ordinary GC cycles 1/4 |
|---|---:|---:|---:|---:|---:|---:|
| base-editorial | 42/4/0 | 6432 | 158.8 | 0.7 | 1589810 | 7/14 |
| fragmented | 42/4/0 | 6432 | 158.8 | 0.7 | 1589810 | 3/14 |
| unclassified | 42/4/0 | 7244 | 158.8 | 0.7 | 1589810 | 8/15 |
| base-owned-region | 42/4/0 | 6432 | 158.8 | 0.7 | 1589810 | 5/15 |
| table-headers | 42/4/0 | 6432 | 158.8 | 0.7 | 1589810 | 4/13 |
| document-support | 42/4/0 | 6432 | 158.8 | 0.7 | 1589810 | 5/14 |
| primary-column-support | 42/4/0 | 6450 | 158.8 | 0.7 | 1589810 | 5/14 |

| Candidate/reference | Matched p95 ratio 1/4 | Throughput ratio 1/4 | RSS ratio 1/4 | Stage GC bytes/doc ratio 1/4 | Content/metadata/failed parity |
|---|---:|---:|---:|---:|---|
| fragmented/base-editorial | 1.074/0.994 | 0.946/1.010 | 1.566/1.004 | 1.015/1.010 | yes / yes / yes |
| unclassified/base-editorial | 1.084/1.285 | 0.908/0.810 | 1.034/1.001 | 1.093/1.074 | no / no / yes |
| table-headers/base-owned-region | 0.951/1.052 | 1.030/0.996 | 1.024/1.004 | 1.001/1.000 | yes / yes / yes |
| document-support/base-owned-region | 0.945/1.040 | 1.054/0.981 | 1.007/1.023 | 1.008/1.000 | yes / yes / yes |
| primary-column-support/document-support | 1.007/0.968 | 0.979/1.023 | 1.008/0.996 | 0.998/1.008 | no / no / yes |

Stage latency by parser-visible size (p50/p95 ms, one-worker; same cohort per mode):

| Mode | medium | small |
|---|---:|---:|
| base-editorial | 3.574/4.997 | 1.014/2.003 |
| fragmented | 3.731/5.782 | 1.071/2.352 |
| unclassified | 3.853/5.583 | 1.124/2.694 |
| base-owned-region | 3.852/5.549 | 1.081/2.272 |
| table-headers | 3.744/5.509 | 1.043/2.189 |
| document-support | 3.720/5.202 | 1.059/2.271 |
| primary-column-support | 3.797/5.308 | 1.033/2.283 |

### evidence-identity

Timed attempts: ordinary 18,630; counted 18,630.

| Mode | p50 ms 1/4 | p95 ms 1/4 | docs/s 1/4 | Peak RSS MiB 1/4 | Native parses/attempt | GC bytes/doc 1/4 | GC alloc req/doc 1/4 |
|---|---:|---:|---:|---:|---:|---:|---:|
| base-alternates | 2.266/4.396 | 4.518/14.808 | 412/623 | 51.4/69.1 | 0.935 | 1598114/1669505 | 4765.8/4766.4 |
| alternates | 2.281/4.722 | 5.290/15.310 | 367/617 | 52.2/68.9 | 0.935 | 1637183/1708285 | 4892.7/4894.3 |
| structured-alternates | 2.388/4.436 | 4.646/12.771 | 414/705 | 52.5/68.9 | 0.935 | 1598447/1674646 | 4775.4/4776.3 |
| base-discussion | 2.365/4.364 | 4.780/11.368 | 403/779 | 35.6/64.4 | 0.935 | 1574846/1650978 | 4251.4/4251.9 |
| discussion | 2.846/5.330 | 4.557/14.040 | 367/607 | 51.3/68.5 | 0.935 | 1977276/2073844 | 4717.2/4719.0 |
| base-source-metadata | 2.484/5.181 | 4.844/12.517 | 397/669 | 52.4/72.0 | 0.935 | 1661736/1747930 | 5701.1/5702.1 |
| source-metadata | 2.565/5.006 | 4.790/15.524 | 364/576 | 54.3/64.6 | 0.935 | 1682285/1750181 | 6244.1/6245.4 |
| base-metadata | 2.430/5.060 | 4.672/12.872 | 396/625 | 52.3/72.3 | 0.935 | 1652535/1727576 | 5690.4/5691.4 |
| metadata | 2.431/5.245 | 4.497/13.541 | 393/616 | 35.0/66.4 | 0.935 | 1674680/1745848 | 6231.4/6232.3 |

Output and allocator normalization (one-worker medians; native requests/bytes are from separate counted binary):

| Mode | Emitted / quarantined / rejected | Output bytes/attempt | Native alloc requests/attempt | Native realloc requests/attempt | Native requested bytes/attempt | Ordinary GC cycles 1/4 |
|---|---:|---:|---:|---:|---:|---:|
| base-alternates | 42/4/0 | 6412 | 158.8 | 0.7 | 1589810 | 4/11 |
| alternates | 42/4/0 | 6412 | 158.8 | 0.7 | 1589810 | 4/11 |
| structured-alternates | 42/4/0 | 6412 | 158.8 | 0.7 | 1589810 | 4/13 |
| base-discussion | 42/4/0 | 6412 | 158.8 | 0.7 | 1589810 | 6/12 |
| discussion | 43/3/0 | 8228 | 158.8 | 0.7 | 1589810 | 5/14 |
| base-source-metadata | 42/4/0 | 6421 | 158.8 | 0.7 | 1589810 | 4/11 |
| source-metadata | 42/4/0 | 6421 | 158.8 | 0.7 | 1589810 | 2/12 |
| base-metadata | 42/4/0 | 6412 | 158.8 | 0.7 | 1589810 | 4/12 |
| metadata | 42/4/0 | 6412 | 158.8 | 0.7 | 1589810 | 6/12 |

| Candidate/reference | Matched p95 ratio 1/4 | Throughput ratio 1/4 | RSS ratio 1/4 | Stage GC bytes/doc ratio 1/4 | Content/metadata/failed parity |
|---|---:|---:|---:|---:|---|
| alternates/base-alternates | 1.193/1.159 | 0.900/0.834 | 1.013/0.989 | 1.024/1.017 | yes / no / yes |
| structured-alternates/base-alternates | 0.986/1.044 | 0.999/0.929 | 1.017/0.994 | 1.000/0.999 | yes / yes / yes |
| discussion/base-discussion | 0.976/1.459 | 0.896/0.792 | 1.459/1.075 | 1.256/1.252 | no / no / no |
| source-metadata/base-source-metadata | 1.056/1.206 | 0.952/0.883 | 1.037/0.895 | 1.012/1.008 | yes / no / yes |
| metadata/base-metadata | 0.997/1.389 | 1.004/0.840 | 0.663/0.914 | 1.013/1.008 | yes / no / yes |

Stage latency by parser-visible size (p50/p95 ms, one-worker; same cohort per mode):

| Mode | medium | small |
|---|---:|---:|
| base-alternates | 3.110/4.589 | 0.960/1.767 |
| alternates | 3.438/6.107 | 0.899/1.693 |
| structured-alternates | 3.178/4.721 | 0.935/1.755 |
| base-discussion | 3.301/4.985 | 0.966/1.795 |
| discussion | 3.377/4.597 | 1.213/3.034 |
| base-source-metadata | 3.410/5.007 | 0.946/1.843 |
| source-metadata | 3.463/5.106 | 1.004/2.198 |
| base-metadata | 3.387/4.905 | 0.985/2.052 |
| metadata | 3.373/4.629 | 0.993/1.964 |

Total timed attempts: 52,900 ordinary + 52,900 counted = 105,800.

### Direct compiler entry counts

One-worker compiler-profile builds include preflight verification + timed pass; 46 documents x2.

| Mode | Pruning calls | Sibling-index calls | Consent-index calls |
|---|---:|---:|---:|
| reference-fused | 172 | 168 | 170 |
| candidate-fused | 172 | 168 | 170 |
| reference-full | 394 | 386 | 390 |
| candidate-old-full | 320 | 312 | 316 |
| candidate-generalized | 268 | 268 | 312 |
| candidate-generalized-source | 268 | 268 | 312 |

### Native wall-stack observations

Approximate overlapping allocator/copy stack observations, not call counts or byte totals.

| Mode | Stage observations | Largest three phase categories | Allocator-stack samples | Copy-stack samples |
|---|---:|---|---:|---:|
| reference-fused | 8,318 | parse_tree 59.9%, legacy_article_select 12.2%, shared_facts 8.4% | 1,611 | 736 |
| candidate-fused | 8,218 | parse_tree 62.5%, legacy_article_select 13.2%, shared_facts 12.4% | 1,241 | 408 |
| reference-full | 8,193 | parse_tree 51.9%, legacy_article_select 20.1%, shared_facts 7.5% | 1,985 | 639 |
| candidate-old-full | 8,416 | parse_tree 52.5%, legacy_article_select 22.3%, markdown_render 6.6% | 1,390 | 425 |
| candidate-generalized | 8,279 | parse_tree 41.0%, legacy_article_select 19.4%, alternate_representation 8.3% | 1,425 | 385 |
| candidate-generalized-source | 8,434 | parse_tree 42.0%, legacy_article_select 13.1%, markdown_render 11.2% | 1,624 | 201 |
