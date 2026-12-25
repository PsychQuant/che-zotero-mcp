## 1. A public item to keep

- [x] 1.1 A merge makes nothing public without a question: the merge stops before its first write and lists every field that would become public; verified by `testNoFieldOfAPrivateDuplicateBecomesPublic` and `testOnlyWhatPrivateDuplicatesGiveIsListedAsPublic`
- [x] 1.2 A merge makes nothing public without a question: the kept item can be taken out of My Publications first, and an unclear answer counts as public; verified by `testAnItemThatIsTakenOutOfMyPublicationsGetsEverything` and `testAnUnclearAnswerAboutMyPublicationsCountsAsPublic`
- [x] 1.3 A merge makes nothing public without a question: a merge that makes nothing public is not stopped, and a moved note stays private; verified by `testAPublicItemIsMergedWhenNothingBecomesPublic`
- [x] 1.4 A merge loses no content without a word: tags and collections can be named in `drop_fields`; verified by `testTagsAndCollectionsCanBeLeftOut`
