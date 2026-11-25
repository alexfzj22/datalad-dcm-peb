#!/usr/bin/env bash
set -euo pipefail

echo "======================================="
echo "   ENKI PEB PIPELINE DRIVER"
echo "======================================="

ROOT_DS="$(pwd)"
SUBMIT_FILE="code/process.condor_peb_submit"
MERGE_SCRIPT="code/merge_peb_results.sh"

# ------------------------------------------------------------
# 1. DATASET SAFETY CHECK
# ------------------------------------------------------------
echo "[1/6] Checking dataset state..."

git diff --quiet || {
    echo "❌ Dataset has uncommitted changes"
    exit 1
}

test ! -f .git/MERGE_HEAD || {
    echo "❌ Merge in progress"
    exit 1
}

git annex fsck --fast >/dev/null

echo "✅ Dataset clean"

# ------------------------------------------------------------
# 2. SUBMIT JOBS
# ------------------------------------------------------------
echo "[2/6] Submitting HTCondor jobs..."

SUBMIT_OUTPUT=$(condor_submit "$SUBMIT_FILE")
echo "$SUBMIT_OUTPUT"

CLUSTER_ID=$(echo "$SUBMIT_OUTPUT" | grep -oP 'cluster \K[0-9]+')

if [[ -z "$CLUSTER_ID" ]]; then
    echo "❌ Could not detect cluster ID"
    exit 1
fi

echo "Cluster ID: $CLUSTER_ID"

# ------------------------------------------------------------
# 3. WAIT FOR JOB COMPLETION
# ------------------------------------------------------------
echo "[3/6] Waiting for jobs to finish..."

while true; do
    RUNNING=$(condor_q "$CLUSTER_ID" | tail -n +2 | wc -l)

    if [[ "$RUNNING" -eq 0 ]]; then
        break
    fi

    echo "Jobs remaining: $RUNNING"
    sleep 30
done

echo "✅ All jobs finished"

# ------------------------------------------------------------
# 4. MERGE RESULTS
# ------------------------------------------------------------
echo "[4/6] Merging job branches..."

bash "$MERGE_SCRIPT"

echo "✅ Merge complete"

# ------------------------------------------------------------
# 5. PUSH RESULTS
# ------------------------------------------------------------
echo "[5/6] Pushing results..."

datalad push --to peb_out
datalad push --to peb_in

echo "✅ Results pushed"

# ------------------------------------------------------------
# 6. FINAL HEALTH CHECK
# ------------------------------------------------------------
echo "[6/6] Final dataset check..."

git annex fsck --fast >/dev/null
datalad status

echo "======================================="
echo "✅ PEB PIPELINE FINISHED SUCCESSFULLY"
echo "======================================="
