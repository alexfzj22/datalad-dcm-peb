#!/usr/bin/env bash
set -euo pipefail

# OpenNeuro one-group PEB execution.
# Uses the existing dcm_peb_one_group.m scientific function.

: "${MATLAB_CMD:?MATLAB_CMD is not set}"
: "${SPM12_PATH:?SPM12_PATH is not set}"

PEB="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
DCM="$(cd "$PEB/../dcm" && pwd -P)"

SUBIDS="$PEB/code/covariates/subids_openneuro20.txt"
INPUT="$DCM/dcm_output/dcm_models"

OUTDIR="$PEB/peb_results/emdn"
RESULT="$OUTDIR/PEB_onegroup_results_emdn.mat"
MATRIX="$OUTDIR/bma_A_emdn_Intercept.csv"
MANIFEST="$OUTDIR/PEB_openneuro20_input_provenance.txt"

test -f "$SUBIDS"
test -x "$MATLAB_CMD"
test -d "$SPM12_PATH"

mkdir -p "$OUTDIR"

DCM_COMMIT="$(git -C "$DCM" rev-parse HEAD)"
PEB_COMMIT="$(git -C "$PEB" rev-parse HEAD)"

# Create an explicit record of all input model revisions.
{
    echo "Network=emdn"
    echo "Analysis=one_group_intercept"
    echo "NumberOfParticipants=20"
    echo "DCMModuleCommit=$DCM_COMMIT"
    echo "PEBModuleCommitAtExecution=$PEB_COMMIT"
    echo "SPM12Path=$SPM12_PATH"
} >| "$MANIFEST"

COUNT=0

while IFS= read -r ID || [[ -n "$ID" ]]; do
    [[ -z "$ID" ]] && continue

    FILE="dcm_output/dcm_models/spDCM_sub-${ID}_emdn_model.mat"

    (
        cd "$DCM"
        datalad get "$FILE"
    )

    test -f "$DCM/$FILE" || {
        echo "ERROR: Missing input model: $FILE" >&2
        exit 1
    }

    BLOB="$(git -C "$DCM" rev-parse "HEAD:$FILE")"

    KEY=""
    if git -C "$DCM" annex lookupkey "$FILE" >/dev/null 2>&1; then
        KEY="$(git -C "$DCM" annex lookupkey "$FILE")"
    fi

    {
        echo "Subject=sub-$ID"
        echo "DCMFile=$FILE"
        echo "DCMGitBlob=$BLOB"
        echo "DCMAnnexKey=$KEY"
    } >> "$MANIFEST"

    COUNT=$((COUNT + 1))
done < "$SUBIDS"

if [[ "$COUNT" -ne 20 ]]; then
    echo "ERROR: Expected 20 DCM models, found $COUNT" >&2
    exit 1
fi

echo "Verified $COUNT DCM inputs."
echo "Starting one-group PEB estimation..."

cd "$PEB"

MATCMD="addpath(fullfile(pwd,'code','pipeline')); input_path=fullfile(pwd,'..','dcm','dcm_output','dcm_models'); subids_file=fullfile(pwd,'code','covariates','subids_openneuro20.txt'); dcm_peb_one_group(input_path,pwd,'emdn','SubIDsFile',subids_file); S=load('peb_results/emdn/PEB_onegroup_results_emdn.mat'); assert(isfield(S,'out') && isfield(S.out,'PEB') && isfield(S.out,'BMA')); A=readmatrix('peb_results/emdn/bma_A_emdn_Intercept.csv'); assert(isequal(size(A),[6,6])); assert(all(isfinite(A(:)))); disp('SUCCESS: OpenNeuro PEB validated');"

"$MATLAB_CMD" -batch "$MATCMD"

test -f "$RESULT"
test -f "$MATRIX"
test -f "$MANIFEST"

echo "SUCCESS: OpenNeuro one-group PEB completed."
