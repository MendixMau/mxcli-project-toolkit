#!/bin/bash
# usage: make-prompts.sh  -> writes arm-A.prompt (current: long brief + project build plan) and arm-B.prompt (short brief only)
cd "$(dirname "$0")"
{ cat task.txt; echo; echo "=== MODULE BRIEF ==="; cat brief-long.md; echo; echo "=== PROJECT BUILD PLAN ==="; cat build-plan.md; } > arm-A.prompt
{ cat task.txt; echo; echo "=== MODULE BRIEF ==="; cat brief-short.md; } > arm-B.prompt
wc -w arm-A.prompt arm-B.prompt
