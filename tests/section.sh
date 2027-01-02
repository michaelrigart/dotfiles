# Sections of a suite marked `# test-parts: <n>`; sourced by bash and zsh suites (tests/AGENTS.md, "A suite in parts").
#
#   if section; then      part k of the suite runs the k-th section; every part runs what is outside
#   ...
#   section_end; fi
#   sections_done         once, after the last section: the runner compares the count with <n>
#
# The runner sets RUN_PART. A suite started by itself does not have it and runs every section. It is taken
# out of the environment, so that a suite which starts another one does not hand its own part on.
SECTION_PART=${RUN_PART:-} SECTION_COUNT=0 SECTION_OPEN=0 SECTION_RAN=0
unset RUN_PART
# bash and zsh give up a whole `if` on some errors, and go on after it.
section_closed() {
  [ "$SECTION_OPEN" = 0 ] || { echo "  FAIL: section $SECTION_COUNT stopped before its end"; exit 1; }
}
section() {
  section_closed
  SECTION_COUNT=$((SECTION_COUNT + 1))
  [ "${SECTION_PART:-$SECTION_COUNT}" = "$SECTION_COUNT" ] || return 1
  SECTION_OPEN=1 SECTION_RAN=1
}
section_end() { SECTION_OPEN=0; }
# A part without a section would pass on the checks outside the sections alone.
sections_done() {
  section_closed
  [ "$SECTION_RAN" = 1 ] || { echo "RUN_PART=$SECTION_PART names none of the $SECTION_COUNT sections of this suite" >&2; exit 2; }
  echo "sections: $SECTION_COUNT"
}
