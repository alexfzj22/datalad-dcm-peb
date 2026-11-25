# Module 3 — Parametric Empirical Bayes

DataLad module for group-level analysis of spectral DCMs
using SPM12 Parametric Empirical Bayes (PEB).

## Analyses

- One-group PEB: 20 OpenNeuro participants
- Age/sex PEB: 17 participants with complete covariate data

The covariate analysis uses centered age and sex variables,
with sex coded F=0 and M=1.

## Main entry points

    bash code/run_peb_openneuro.sh
    bash code/run_peb_covariates_openneuro.sh

Requires the corresponding DCM models from Module 2,
MATLAB_CMD and SPM12_PATH.

## Outputs

- Group-level PEB and Bayesian model averaging results
- Connectivity matrix CSVs
- Input provenance manifests

The recommended execution method is the orchestration script
in the parent superdataset.
