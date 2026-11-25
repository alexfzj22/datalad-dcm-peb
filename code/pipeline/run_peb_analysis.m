function run_peb_analysis(input_path, root_ds, network, varargin)
%RUN_PEB_ANALYSIS Run one-group and covariate PEB analyses.
%
% Required inputs
%   input_path : path containing subject-level DCM models
%   root_ds    : root of the current PEB dataset clone
%   network    : network label, e.g. 'emdn'
%
% Optional name/value inputs
%   'SubIDsFile'     : participant list
%   'CovariatesFile' : age/sex covariate file

p = inputParser;

p.addRequired('input_path', ...
    @(x) ischar(x) || isstring(x));

p.addRequired('root_ds', ...
    @(x) ischar(x) || isstring(x));

p.addRequired('network', ...
    @(x) ischar(x) || isstring(x));

p.addParameter( ...
    'SubIDsFile', ...
    'code/covariates/subids_peb.txt', ...
    @(x) ischar(x) || isstring(x));

p.addParameter( ...
    'CovariatesFile', ...
    'code/covariates/age_sex_peb.txt', ...
    @(x) ischar(x) || isstring(x));

p.parse(input_path, root_ds, network, varargin{:});
opt = p.Results;

subids_file = char(opt.SubIDsFile);
agesex_file = char(opt.CovariatesFile);

fprintf('PEB network:         %s\n', char(network));
fprintf('Participant file:    %s\n', subids_file);
fprintf('Covariates file:     %s\n', agesex_file);
fprintf('DCM input directory: %s\n', char(input_path));
fprintf('PEB output root:     %s\n', char(root_ds));

if ~isfile(subids_file)
    error('Participant file does not exist: %s', subids_file);
end

if ~isfile(agesex_file)
    error('Covariates file does not exist: %s', agesex_file);
end

subids = readlines(subids_file);
subids = strip(subids);
subids(subids == "") = [];

covariates = readmatrix(agesex_file);

if numel(subids) ~= size(covariates, 1)
    error(['Subject/covariate mismatch: %d participant IDs but ' ...
           '%d covariate rows.'], ...
           numel(subids), size(covariates, 1));
end

fprintf('Number of validation participants: %d\n', numel(subids));
fprintf('Number of covariates:              %d\n', size(covariates, 2));

dcm_peb_one_group( ...
    input_path, ...
    root_ds, ...
    network, ...
    'SubIDsFile', subids_file);

dcm_peb_covariates_group( ...
    input_path, ...
    root_ds, ...
    network, ...
    'SubIDsFile', subids_file, ...
    'CovariatesFile', agesex_file);

fprintf('=== PEB ANALYSIS FINISHED ===\n');

end
