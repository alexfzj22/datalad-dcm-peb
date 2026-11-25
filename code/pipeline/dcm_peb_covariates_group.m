function out = dcm_peb_covariates_group(input_path, root_ds, net_label, varargin)
% dcm_peb_covariates_group
%
% PEB for DCMs with covariates (at least Age), and exports:
% - PEB mean (intercept) and covariate effects (e.g., Age) for A
% - BMA mean and covariate effects for A
% - BMA posterior probability for A
%
% Additionally, for net_label = 'edmn_emdn', splits A into:
%   within-eDMN, within-eMDN, between networks
%
% REQUIRED
%   input_path : folder with spDCM_*_model.mat files
%   root_ds    : dataset root where outputs go (peb_results/)
%   net_label  : 'edmn' | 'emdn' | 'edmn_emdn' (adjust to your naming)
%
% OPTIONAL name/value
%   'SubIDsFile'      : default 'subids_peb.txt'
%   'CovariatesFile'  : default 'age_sex_peb.txt'   (must include Age in col 1)
%   'CovariateNames'  : default {'Age'}            (cols 1..k)
%   'SPMPath'         : defaults to the SPM12_PATH environment variable
%   'WithinSplitN'    : for edmn_emdn split, default 12 (first 12 nodes = eDMN)
%   'Field'           : default {'A'}
%
% Output struct 'out' contains PEB/BMA/BRM/DCMs and exported matrices.

% -----------------------------
% Parse inputs
% -----------------------------
default_spm_path = getenv('SPM12_PATH');

p = inputParser;
p.addParameter('SubIDsFile', ...
    'code/covariates/subids_peb.txt', ...
    @(x)ischar(x)||isstring(x));
p.addParameter('CovariatesFile', ...
    'code/covariates/age_sex_peb.txt', ...
    @(x)ischar(x)||isstring(x));
p.addParameter('CovariateNames', {'Age','Sex'}, @(x)iscell(x));
p.addParameter('SPMPath', ...
    default_spm_path, ...
    @(x)ischar(x)||isstring(x));
p.addParameter('WithinSplitN',12,...
    @(x)isnumeric(x)&&isscalar(x)&&x>0);
p.addParameter('Field',{'A'},@(x)iscell(x));
p.addParameter('OutputSubdir', net_label, ...
    @(x)ischar(x)||isstring(x));

p.parse(varargin{:});
opt = p.Results;

if isempty(opt.SPMPath)
    error(['SPMPath is empty. Set the SPM12_PATH environment variable ' ...
           'or provide ''SPMPath'' explicitly when calling this function.']);
end

if ~isfolder(opt.SPMPath)
    error('SPM12 directory does not exist: %s', opt.SPMPath);
end

%% ------------------------------------------------------------
% Resolve paths relative to dataset root
%% ------------------------------------------------------------

subids_file = char(opt.SubIDsFile);
agesex_file = char(opt.CovariatesFile);

if ~isfile(subids_file)
    subids_file = fullfile(char(root_ds), subids_file);
end

if ~isfile(agesex_file)
    agesex_file = fullfile(char(root_ds), agesex_file);
end

% canonical absolute paths (important on HTCondor)
subids_file = char(java.io.File(subids_file).getCanonicalPath());
agesex_file = char(java.io.File(agesex_file).getCanonicalPath());

assert(isfile(subids_file), ...
    'SubIDs file not found: %s', subids_file);

assert(isfile(agesex_file), ...
    'Covariates file not found: %s', agesex_file);

%% ------------------------------------------------------------
% Add SPM
%% ------------------------------------------------------------
addpath(genpath(char(opt.SPMPath)));

%% ------------------------------------------------------------
% Load subject IDs safely
%% ------------------------------------------------------------
% Read participant identifiers without removing leading zeros.
subids = readlines(subids_file);
subids = strip(subids);
subids(subids == "") = [];
subids = cellstr(subids);

num_subj = numel(subids);

if num_subj == 0
    error('No participant IDs found in %s', subids_file);
end

%% ------------------------------------------------------------
% Load covariates
%% ------------------------------------------------------------
covs = readmatrix(agesex_file);

if size(covs,1) ~= num_subj
    error('Covariate rows (%d) do not match participants (%d).', ...
        size(covs,1), num_subj);
end

if any(~isfinite(covs(:)))
    error('Covariates contain missing or non-finite values.');
end

k = size(covs,2);

if k ~= numel(opt.CovariateNames)
    error(['CovariatesFile has %d columns but CovariateNames ' ...
           'has %d entries.'], k, numel(opt.CovariateNames));
end

%% ------------------------------------------------------------
% Center covariates (PEB best practice)
%% ------------------------------------------------------------
covs_centered = covs - mean(covs,1,'omitnan');

% Design matrix: intercept + covariates (use first k columns provided)
X = ones(num_subj, 1 + k);
X(:,2:end) = covs_centered;

% PEB priors (same style as your original)
pc   = 1;
C    = 5.7074;
rfx  = pc / C; %#ok<NASGU>

M       = struct();
M.alpha = 1;
M.beta  = 16;
M.hE    = 0;
M.hC    = 1/16;
M.X     = X;
M.bmr   = 'true';
M.gamma = 0;

% Q selection (keep your prior behavior)
switch lower(net_label)
    case 'emdn'
        M.Q = 'single';
    case 'edmn'
        M.Q = 'single';
    case 'edmn_emdn'
        M.Q = 'single';
    otherwise
        M.Q = 'all';
end

field = opt.Field;

% -----------------------------
% Load GCMs (curr_DCM)
% -----------------------------
name_prefix = 'spDCM_sub-';
name_suffix = ['_' net_label '_model.mat'];

GCMs = cell(num_subj,1);
for i = 1:num_subj
    curr_full_name = [name_prefix, subids{i}, name_suffix];
    curr_path_to_dcm = fullfile(input_path, curr_full_name);

    if ~exist(curr_path_to_dcm,'file')
        error('Missing DCM file: %s', curr_path_to_dcm);
    end

    S = load(curr_path_to_dcm);
    if isfield(S,'curr_DCM')
        GCMs{i,1} = S.curr_DCM;
    elseif isfield(S,'DCM')
        GCMs{i,1} = S.DCM;
    else
        error('No curr_DCM/DCM found in %s', curr_path_to_dcm);
    end
end

% -----------------------------
% Run PEB + BMA
% -----------------------------
[PEB, DCMs] = spm_dcm_peb(GCMs, M, field);
[BMA, BRM]  = spm_dcm_peb_bmc(PEB);

% -----------------------------
% Output folder
% -----------------------------
peb_results_folder = 'peb_results';
output_path = fullfile(root_ds, peb_results_folder, ...
    char(opt.OutputSubdir));

if ~isfolder(output_path)
    [ok, msg, msgid] = mkdir(output_path);

    if ~ok
        error('Failed to create covariate PEB output directory "%s": %s [%s]', ...
              output_path, msg, msgid);
    end
end

fprintf('Covariate PEB output directory:\n%s\n', output_path);


out = struct();
out.PEB = PEB;
out.BMA = BMA;
out.BRM = BRM;
out.net_label = net_label;
out.X = X;
out.nodes_names=DCMs{1}.Y.name;

out_prefix = fullfile( ...
    output_path, ...
    sprintf('PEB_group_results_%s.mat', net_label));

fprintf('Saving covariate PEB result:\n%s\n', out_prefix);

save(out_prefix, 'out', '-v7.3');


% -----------------------------
% Export A-matrix effects (mean + each covariate)
% PEB.Ep is (nParams x nRegressors), regressor1 = intercept
% -----------------------------

% ------------------------------------------------------------
% Export PEB and BMA effects separately for every regressor
% ------------------------------------------------------------

n_nodes = DCMs{1}.n;
n_conn = n_nodes * n_nodes;

reg_names = [{'Intercept'}, opt.CovariateNames];

nReg = size(X, 2);

% This export requires exactly the 36 A parameters
% in the expected SPM parameter order for the six-node model.
% Stop rather than export incorrectly mapped matrices.
if size(PEB.Ep,1) ~= n_conn || size(PEB.Ep,2) ~= nReg
    error('Unexpected PEB parameter dimensions: %s', ...
        mat2str(size(PEB.Ep)));
end

% The BMA can be returned as a matrix or as a vector.
% Accept the matrix form directly. Inspect other layouts
% before interpreting their regressor ordering.
% ------------------------------------------------------------
% Restore the regressor-specific BMA parameter matrices.
%
% SPM12 may return BMA.Ep and BMA.Pp as column vectors.
% MATLAB column-major ordering:
%   1:36   = Intercept
%   37:72  = Age
%   73:108 = Sex
% ------------------------------------------------------------

expected_elements = n_conn * nReg;

assert(numel(BMA.Ep) == expected_elements, ...
    'Unexpected number of BMA estimates.');

assert(numel(BMA.Pp) == expected_elements, ...
    'Unexpected number of BMA posterior probabilities.');

bma_effects = reshape(full(BMA.Ep), n_conn, nReg);

bma_probabilities = reshape(full(BMA.Pp), n_conn, nReg);

fprintf('BMA effects: %s\n', mat2str(size(bma_effects)));
fprintf('BMA probabilities: %s\n', ...
    mat2str(size(bma_probabilities)));

for r = 1:nReg

    tag = reg_names{r};

    A_peb = full(reshape(PEB.Ep(:,r), n_nodes, n_nodes));
    A_bma = full(reshape(bma_effects(:,r), n_nodes, n_nodes));
    A_pp = full(reshape(bma_probabilities(:,r), n_nodes, n_nodes));

    writematrix(A_peb, fullfile(output_path, ...
        sprintf('peb_A_%s_%s.csv', net_label, tag)));

    writematrix(A_bma, fullfile(output_path, ...
        sprintf('bma_A_%s_%s.csv', net_label, tag)));

    writematrix(A_pp, fullfile(output_path, ...
        sprintf('bma_PP_A_%s_%s.csv', net_label, tag)));

end

fprintf('PEB/BMA matrices exported for %d regressors.\n', nReg);

% -----------------------------
% For combined network: split within/between blocks
% Assumption: first WithinSplitN nodes are eDMN, remaining are eMDN
% -----------------------------
if strcmpi(net_label,'edmn_emdn')
    ksplit = opt.WithinSplitN;
    if ksplit >= n_nodes
        error('WithinSplitN (%d) must be < n_nodes (%d) for edmn_emdn split.', ksplit, n_nodes);
    end

    idx_edmn = 1:ksplit;
    idx_emdn = (ksplit+1):n_nodes;

    % Export split matrices for Intercept and Age (if present)
    % Intercept = 1
    % Age = 2 (if you used Age as first covariate column)
	if ~exist('reg_names','var') || isempty(reg_names)
    		reg_names = arrayfun(@(i) sprintf('Reg%d', i), 1:size(PEB.Ep,2), 'UniformOutput', false);
	end

	wanted_regs = [1 2 3]; % Intercept, Age, Sex (adjust if needed)
	wanted_regs = wanted_regs(wanted_regs <= numel(reg_names));

    for r = wanted_regs
	A_eff = reshapeA(PEB.Ep(:,r));   % regressor-specific estimate

        A_within_edmn = A_eff(idx_edmn, idx_edmn);
        A_within_emdn = A_eff(idx_emdn, idx_emdn);
        A_between_12  = A_eff(idx_edmn, idx_emdn);
        A_between_21  = A_eff(idx_emdn, idx_edmn);

        tag = reg_names{r};

        writematrix(A_within_edmn, fullfile(output_path, sprintf('bma_A_edmn_emdn_within_eDMN_%s.csv', tag)));
        writematrix(A_within_emdn, fullfile(output_path, sprintf('bma_A_edmn_emdn_within_eMDN_%s.csv', tag)));
        writematrix(A_between_12,  fullfile(output_path, sprintf('bma_A_edmn_emdn_between_eDMNtoEMDN_%s.csv', tag)));
        writematrix(A_between_21,  fullfile(output_path, sprintf('bma_A_edmn_emdn_between_eMDNtoEDMN_%s.csv', tag)));
    end
end

end
