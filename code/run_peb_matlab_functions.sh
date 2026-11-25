#!/usr/bin/env bash

set -euo pipefail

# ------------------------------------------------------------
# Validate arguments
# ------------------------------------------------------------

if [[ "$#" -ne 3 ]]; then
    echo "Usage: $0 <DCM-input-path> <dataset-root> <network>" >&2
    exit 2
fi

INPUT_PATH="$1"
ROOT_DS="$2"
NETWORK="$3"

: "${MATLAB_CMD:?ERROR: MATLAB_CMD is not defined}"
: "${SPM12_PATH:?ERROR: SPM12_PATH is not defined}"

# ------------------------------------------------------------
# Locale and headless MATLAB configuration
# ------------------------------------------------------------

unset LANGUAGE

if locale -a 2>/dev/null | grep -qi '^C\.utf8$'; then
    export LANG=C.utf8
    export LC_ALL=C.utf8
elif locale -a 2>/dev/null | grep -qi '^C\.UTF-8$'; then
    export LANG=C.UTF-8
    export LC_ALL=C.UTF-8
else
    export LANG=C
    export LC_ALL=C
fi

# ------------------------------------------------------------
# Isolated MATLAB HOME and preferences
# ------------------------------------------------------------

JOB_USER="${USER:-${LOGNAME:-$(id -un 2>/dev/null || echo unknown)}}"

export HOME="/tmp/${JOB_USER}_matlab_home_$$"
export MATLAB_PREFDIR="/tmp/matlab_${JOB_USER}_$$"

mkdir -p \
    "${HOME}/Documents/MATLAB" \
    "${MATLAB_PREFDIR}"

echo "MATLAB HOME:    ${HOME}"
echo "MATLAB_PREFDIR: ${MATLAB_PREFDIR}"

# Headless rendering safeguards.
export MATLAB_USE_USERWORK=1
export LIBGL_ALWAYS_SOFTWARE=1
export MESA_GL_VERSION_OVERRIDE=3.2
export OMP_NUM_THREADS=1

# ------------------------------------------------------------
# Resolve the active DataLad clone
# ------------------------------------------------------------

DATASET_ROOT="$(pwd)"

echo "INPUT_PATH:   ${INPUT_PATH}"
echo "ROOT_DS:      ${ROOT_DS}"
echo "NETWORK:      ${NETWORK}"
echo "DATASET_ROOT: ${DATASET_ROOT}"
echo "MATLAB_CMD:   ${MATLAB_CMD}"
echo "SPM12_PATH:   ${SPM12_PATH}"

if [[ "${ROOT_DS}" != "${DATASET_ROOT}" ]]; then
    echo "WARNING: ROOT_DS differs from the current dataset root." >&2
    echo "         ROOT_DS=${ROOT_DS}" >&2
    echo "         PWD=${DATASET_ROOT}" >&2
fi

# Always use the active isolated clone as the MATLAB output root.
ROOT_DS="${DATASET_ROOT}"

case "${INPUT_PATH}" in
    /*) ;;
    *) INPUT_PATH="${DATASET_ROOT}/${INPUT_PATH}" ;;
esac

if [[ ! -d "${INPUT_PATH}" ]]; then
    echo "ERROR: DCM input directory does not exist:" >&2
    echo "       ${INPUT_PATH}" >&2
    exit 1
fi

# ------------------------------------------------------------
# Resolve cohort files
# ------------------------------------------------------------

SUBIDS_FILE="${PEB_SUBIDS_FILE:-code/covariates/subids_peb.txt}"
COVARIATES_FILE="${PEB_COVARIATES_FILE:-code/covariates/age_sex_peb.txt}"

case "${SUBIDS_FILE}" in
    /*) ;;
    *) SUBIDS_FILE="${DATASET_ROOT}/${SUBIDS_FILE}" ;;
esac

case "${COVARIATES_FILE}" in
    /*) ;;
    *) COVARIATES_FILE="${DATASET_ROOT}/${COVARIATES_FILE}" ;;
esac

if [[ ! -f "${SUBIDS_FILE}" ]]; then
    echo "ERROR: PEB participant file not found:" >&2
    echo "       ${SUBIDS_FILE}" >&2
    exit 1
fi

if [[ ! -f "${COVARIATES_FILE}" ]]; then
    echo "ERROR: PEB covariates file not found:" >&2
    echo "       ${COVARIATES_FILE}" >&2
    exit 1
fi

echo "DCM input path:   ${INPUT_PATH}"
echo "PEB network:      ${NETWORK}"
echo "Participant file: ${SUBIDS_FILE}"
echo "Covariates file:  ${COVARIATES_FILE}"

# ------------------------------------------------------------
# Prepare DataLad-managed PEB outputs for regeneration
# ------------------------------------------------------------

PEB_OUTPUT_DIR="${DATASET_ROOT}/peb_results/${NETWORK}"

mkdir -p "${PEB_OUTPUT_DIR}"

if [[ ! -d "${PEB_OUTPUT_DIR}" ]]; then
    echo "ERROR: Could not create PEB output directory:" >&2
    echo "       ${PEB_OUTPUT_DIR}" >&2
    exit 1
fi

echo "PEB output directory before preparation:"
ls -la "${PEB_OUTPUT_DIR}"

# Existing outputs in a fresh clone can be dangling git-annex symlinks.
# MATLAB cannot overwrite such links when their annex object is absent.
# Remove only the files that this analysis is expected to regenerate.
declare -a EXPECTED_OUTPUTS=(
    "${PEB_OUTPUT_DIR}/PEB_onegroup_results_${NETWORK}.mat"
    "${PEB_OUTPUT_DIR}/PEB_group_results_${NETWORK}.mat"
    "${PEB_OUTPUT_DIR}/bma_A_${NETWORK}_Intercept.csv"
    "${PEB_OUTPUT_DIR}/bma_A_${NETWORK}.csv"
    "${PEB_OUTPUT_DIR}/bma_PP_A_${NETWORK}.csv"
    "${PEB_OUTPUT_DIR}/peb_A_${NETWORK}_Intercept.csv"
    "${PEB_OUTPUT_DIR}/peb_A_${NETWORK}_Age.csv"
    "${PEB_OUTPUT_DIR}/peb_A_${NETWORK}_Sex.csv"
)

for output_file in "${EXPECTED_OUTPUTS[@]}"; do
    if [[ -L "${output_file}" ]]; then
        echo "Removing existing annex output link:"
        echo "  ${output_file}"
        rm -f -- "${output_file}"
    elif [[ -e "${output_file}" ]]; then
        echo "Removing existing output file:"
        echo "  ${output_file}"
        rm -f -- "${output_file}"
    fi
done

echo "PEB output directory prepared for MATLAB:"
ls -la "${PEB_OUTPUT_DIR}"

# ------------------------------------------------------------
# Construct MATLAB command
# ------------------------------------------------------------

# Escape single quotes before embedding paths in MATLAB character vectors.
matlab_escape()
{
    printf '%s' "$1" | sed "s/'/''/g"
}

MATLAB_DATASET_ROOT="$(matlab_escape "${DATASET_ROOT}")"
MATLAB_INPUT_PATH="$(matlab_escape "${INPUT_PATH}")"
MATLAB_ROOT_DS="$(matlab_escape "${ROOT_DS}")"
MATLAB_NETWORK="$(matlab_escape "${NETWORK}")"
MATLAB_SUBIDS_FILE="$(matlab_escape "${SUBIDS_FILE}")"
MATLAB_COVARIATES_FILE="$(matlab_escape "${COVARIATES_FILE}")"

MATCMD="addpath(fullfile('${MATLAB_DATASET_ROOT}','code','pipeline')); \
run_peb_analysis( \
'${MATLAB_INPUT_PATH}', \
'${MATLAB_ROOT_DS}', \
'${MATLAB_NETWORK}', \
'SubIDsFile', '${MATLAB_SUBIDS_FILE}', \
'CovariatesFile', '${MATLAB_COVARIATES_FILE}');"

echo "Starting MATLAB PEB analysis..."

# ------------------------------------------------------------
# Run MATLAB
# ------------------------------------------------------------

"${MATLAB_CMD}" \
    -nodisplay \
    -nosplash \
    -batch "${MATCMD}"

# ------------------------------------------------------------
# Validate principal outputs
# ------------------------------------------------------------

ONEGROUP_RESULT="${PEB_OUTPUT_DIR}/PEB_onegroup_results_${NETWORK}.mat"
COVARIATE_RESULT="${PEB_OUTPUT_DIR}/PEB_group_results_${NETWORK}.mat"

for result_file in \
    "${ONEGROUP_RESULT}" \
    "${COVARIATE_RESULT}"
do
    if [[ ! -e "${result_file}" ]]; then
        echo "ERROR: Expected PEB result was not generated:" >&2
        echo "       ${result_file}" >&2
        exit 1
    fi

    echo "PEB result generated: ${result_file}"
done

echo "Generated PEB files:"
find "${PEB_OUTPUT_DIR}" \
    -maxdepth 1 \
    \( -type f -o -type l \) \
    -print |
sort

echo "SUCCESS: MATLAB PEB analysis completed for ${NETWORK}"
