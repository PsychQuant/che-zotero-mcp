## 1. The question

- [x] 1.1 A merge makes nothing public without a question: the error says what others may see and which duplicates leave My Publications; verified by `testAMergeStopsWhereverSomethingIsInMyPublications`, `testEveryFieldThatTheMergeWouldWriteIsListed` and `testAMergeDoesNotChangeWhatIsInMyPublications`
- [x] 1.2 A merge makes nothing public without a question: status 400 is a missing list unless the attachment can have no annotations; verified by `testAMergeStopsWhenItCannotReadWhatIsInMyPublications`

## 2. The trash

- [x] 2.1 A merge refuses items that it cannot carry over: an unclear answer about the trash counts as being there; verified by `testAnUnclearAnswerAboutTheTrashCountsAsInTheTrash`
