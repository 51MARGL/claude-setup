# refactor

0. `architect` — **run this by default.** Skip it only for a rename or an extraction that stays
   inside one project and changes no public surface. When you skip it, say why in one line. When
   step 0 ran, run round 1 of the decision round before step 1. Why: the caller map and the baseline
   use the chosen design.
1. `Explore` — map every caller and every dependency of the code to be changed. Set the breadth to
   `very thorough`.
2. `git` — the branch step.
3. `tester` — the baseline scope. Add no test. For each of the two sets below, record the counts
   and the name of each failed test. Write the counts and the names into `state.md`.
   - the counts of the tests that cover the code from step 1
   - the counts of the full suite of each test project from the scope in "The final suite run" in
     `steps/final-suite.md`. Record them only when criterion (b) in "The system-wide impact
     check" in `steps/final-suite.md` fires on the planned change. Otherwise record the
     covering-test baseline only. No diff exists yet, so decide from the `architect` and `Explore`
     output.
4. `planner` — plan the change. Give it the path of `design-note.md`, the `Explore` caller map, and the
   baseline counts from step 3.
5. The plan-confirm stop. See "The plan-confirm stop" in `orchestrate.md`.
6. Implementer — make the change with no behaviour change. Run one implementer for each chunk
   file, in order. Run `git status` before and after each chunk.
7. `tester` — the test step. Run the covering tests from step 3. It can add tests. Each test of the
   covering-test baseline that passed must still pass. A test that failed at the baseline and still
   fails is not a failure of the refactor. Count the new tests separately. Give `tester` the names of
   the failed tests of the covering-test baseline.
8. The review step: `reviewer`, with each `Focus:` line that a guard adds. See "The guards" in
   `orchestrate.md`.
9. Fix pass — see `steps/fix-pass.md`.
10. `docs-updater` — the docs step.
11. `tester` — the final suite run. See `steps/final-suite.md`. Give `tester` the names of the
   failed tests of each baseline from step 3. Each
   test of the full-suite baseline from step 3 that passed must still pass. A test that failed at
   the baseline and still fails is not a failure of the refactor. Count the new tests separately.
   When step 3 recorded a full-suite baseline, run the full suite, also when criterion (b) does not
   fire on the diff. Otherwise compare the results with the covering-test baseline. When the diff fires criterion (b) but step 3
   recorded no full-suite counts, run the full suite. Write "no baseline" in the final report.
12. `git` — the commit step.
