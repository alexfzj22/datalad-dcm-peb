#!/usr/bin/env bash
set -euo pipefail

echo "=== PEB MERGE SCRIPT START ==="

DATASET_ROOT="$(pwd)"
OUTPUT_REMOTE="peb_out"
INPUT_REMOTE="peb_in"

echo "Dataset: $DATASET_ROOT"

# ------------------------------------------------------------
# Fetch all job branches from output store
# ------------------------------------------------------------
echo "Fetching branches from ${OUTPUT_REMOTE}..."
git fetch ${OUTPUT_REMOTE}

# ------------------------------------------------------------
# Detect job branches
# ------------------------------------------------------------
JOB_BRANCHES=$(git branch -r | grep "${OUTPUT_REMOTE}/job-" | sed "s|${OUTPUT_REMOTE}/||")

if [ -z "$JOB_BRANCHES" ]; then
    echo "No job branches found."
    exit 0
fi

echo "Found job branches:"
echo "$JOB_BRANCHES"

# ------------------------------------------------------------
# Checkout master
# ------------------------------------------------------------
git checkout master

# ------------------------------------------------------------
# Merge each job branch
# ------------------------------------------------------------
for BR in $JOB_BRANCHES
do
    echo "Merging ${BR}..."
    git merge --no-ff "${OUTPUT_REMOTE}/${BR}" -m "Merge ${BR} PEB results"
done

# ------------------------------------------------------------
# Push merged master back to stores
# ------------------------------------------------------------
echo "Pushing merged master to ${OUTPUT_REMOTE}..."
git push ${OUTPUT_REMOTE} master

echo "Pushing merged master to ${INPUT_REMOTE}..."
git push ${INPUT_REMOTE} master

echo "=== MERGE COMPLETED SUCCESSFULLY ==="
