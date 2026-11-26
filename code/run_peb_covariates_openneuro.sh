#!/usr/bin/env bash
set -euo pipefail

# OpenNeuro age/sex PEB for 17 participants.
# Reuses dcm_peb_covariates_group.m.

: "${MATLAB_CMD:?MATLAB_CMD is not set}"
: "${SPM12_PATH:?SPM12_PATH is not set}"

PEB="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
DCM="$(cd "$PEB/../dcm" && pwd -P)"

SUBIDS="$PEB/code/covariates/subids_openneuro17.txt"
COVS="$PEB/code/covariates/age_sex_openneuro17.txt"

OUTDIR="$PEB/peb_results/emdn_openneuro17"
RESULT="$OUTDIR/PEB_group_results_emdn.mat"
MANIFEST="$OUTDIR/PEB_openneuro17_input_provenance.txt"

test -x "$MATLAB_CMD"
test -d "$SPM12_PATH"
test -f "$SUBIDS"
test -f "$COVS"

mkdir -p "$OUTDIR"

COUNT="$(awk 'NF {n++} END {print n+0}' "$SUBIDS")"
N_COV="$(awk 'NF {n++} END {print n+0}' "$COVS")"

if [[ "$COUNT" -ne 17 || "$N_COV" -ne 17 ]]; then
    echo "ERROR: Expected 17 participants and 17 covariate rows" >&2
    exit 1
fi

{
    echo "Dataset=AOMIC-PIOP1"
    echo "Network=emdn"
    echo "Analysis=one_group_age_sex"
    echo "NumberOfParticipants=17"
    echo "Covariates=Age,Sex"
    echo "SexCoding=F:0,M:1"
    echo "Centering=column_means"
    echo "DCMModuleCommit=$(git -C "$DCM" rev-parse HEAD)"
    echo "PEBModuleCommitAtExecution=$(git -C "$PEB" rev-parse HEAD)"
    echo "SPM12Path=$SPM12_PATH"
} >| "$MANIFEST"

while IFS= read -r ID || [[ -n "$ID" ]]; do
    [[ -z "$ID" ]] && continue

    FILE="dcm_output/dcm_models/spDCM_sub-${ID}_emdn_model.mat"

    (
        cd "$DCM"
        datalad get "$FILE"
    )

    if [[ ! -f "$DCM/$FILE" ]]; then
        echo "ERROR: Missing DCM: $FILE" >&2
        exit 1
    fi

    # Support both Git-tracked and Git-annex DCM models.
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

done < "$SUBIDS"

echo "Verified 17 subject-level DCM models."
echo "Starting covariate PEB analysis..."

cd "$PEB"

MATCMD="addpath(fullfile(pwd,'code','pipeline')); input_path=fullfile(pwd,'..','dcm','dcm_output','dcm_models'); out=dcm_peb_covariates_group(input_path,pwd,'emdn','SubIDsFile','code/covariates/subids_openneuro17.txt','CovariatesFile','code/covariates/age_sex_openneuro17.txt','CovariateNames',{'Age','Sex'},'OutputSubdir','emdn_openneuro17'); C=readmatrix('code/covariates/age_sex_openneuro17.txt'); X=[ones(size(C,1),1),C-mean(C,1)]; assert(isequal(size(out.X),[17,3])); assert(max(abs(out.X(:)-X(:)))<1e-10); assert(isequal(size(out.PEB.Ep),[36,3])); assert(numel(out.BMA.Ep)==108); disp('SUCCESS: Covariate PEB estimation validated');"

"$MATLAB_CMD" -batch "$MATCMD"

test -f "$RESULT"

# Validate all nine exported connectivity matrices.
CHECKCMD="p='peb_results/emdn_openneuro17'; effects={'Intercept','Age','Sex'}; prefixes={'peb_A','bma_A','bma_PP_A'}; for i=1:3, for j=1:3, f=fullfile(p,[prefixes{i} '_emdn_' effects{j} '.csv']); A=readmatrix(f); assert(isequal(size(A),[6,6])); assert(all(isfinite(A(:)))); end; end; disp('SUCCESS: All nine connectivity matrices validated');"

"$MATLAB_CMD" -batch "$CHECKCMD"

echo "SUCCESS: OpenNeuro age/sex PEB completed."
