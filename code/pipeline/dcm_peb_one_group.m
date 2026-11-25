function out = dcm_peb_one_group(input_path, root_ds, net_label, varargin)
%DCM_PEB_ONE_GROUP One-group PEB analysis for the DCM A parameters.
%
% out = dcm_peb_one_group(input_path, root_ds, net_label, ...)
%
% Required inputs
%   input_path : directory containing subject-level DCM model files
%   root_ds    : root directory of the active PEB DataLad dataset
%   net_label  : network label, for example 'emdn'
%
% Optional name/value inputs
%   'SubIDsFile' : participant-ID file
%   'SPMPath'    : SPM12 installation path
%   'Field'      : DCM parameter field; default {'A'}
%
% Outputs
%   PEB_onegroup_results_<network>.mat
%   bma_A_<network>_Intercept.csv

% ------------------------------------------------------------
% Parse and validate inputs
% ------------------------------------------------------------

default_spm_path = getenv('SPM12_PATH');

p = inputParser;

p.addRequired( ...
    'input_path', ...
    @(x) ischar(x) || isstring(x));

p.addRequired( ...
    'root_ds', ...
    @(x) ischar(x) || isstring(x));

p.addRequired( ...
    'net_label', ...
    @(x) ischar(x) || isstring(x));

p.addParameter( ...
    'SubIDsFile', ...
    'code/covariates/subids_peb.txt', ...
    @(x) ischar(x) || isstring(x));

p.addParameter( ...
    'SPMPath', ...
    default_spm_path, ...
    @(x) ischar(x) || isstring(x));

p.addParameter( ...
    'Field', ...
    {'A'}, ...
    @(x) iscell(x));

p.parse(input_path, root_ds, net_label, varargin{:});
opt = p.Results;

input_path = char(opt.input_path);
root_ds    = char(opt.root_ds);
net_label  = char(opt.net_label);
spm_path   = char(opt.SPMPath);
field      = opt.Field;

if isempty(spm_path)
    error([ ...
        'SPMPath is empty. Set the SPM12_PATH environment variable ' ...
        'or provide ''SPMPath'' explicitly.']);
end

if ~isfolder(spm_path)
    error('SPM12 directory does not exist: %s', spm_path);
end

if ~isfolder(input_path)
    error('DCM input directory does not exist: %s', input_path);
end

if ~isfolder(root_ds)
    error('PEB dataset root does not exist: %s', root_ds);
end

addpath(genpath(spm_path));

% ------------------------------------------------------------
% Resolve participant-ID file
% ------------------------------------------------------------

subids_file = char(opt.SubIDsFile);

if ~isfile(subids_file)
    subids_file = fullfile(root_ds, subids_file);
end

subids_file = char(java.io.File(subids_file).getCanonicalPath());

if ~isfile(subids_file)
    error('SubIDs file not found: %s', subids_file);
end

fprintf('\n===== ONE-GROUP PEB CONFIGURATION =====\n');
fprintf('Input directory:  %s\n', input_path);
fprintf('Dataset root:     %s\n', root_ds);
fprintf('Network:          %s\n', net_label);
fprintf('Participant file: %s\n', subids_file);
fprintf('SPM12 path:       %s\n', spm_path);

% ------------------------------------------------------------
% Read participant IDs
% ------------------------------------------------------------

% Read participant identifiers as text.
% Preserve leading zeros in OpenNeuro IDs such as 0001.

subids = readlines(subids_file);
subids = strip(subids);
subids(subids == "") = [];

% Convert to a cell array of character vectors for compatibility
% with the existing filename construction.
subids = cellstr(subids);

num_subj = numel(subids);

if num_subj == 0
    error('No participant IDs were found in %s', subids_file);
end

fprintf('Number of participants: %d\n', num_subj);

% ------------------------------------------------------------
% Load subject-level DCM models
% ------------------------------------------------------------

name_prefix = 'spDCM_sub-';
name_suffix = ['_' net_label '_model.mat'];

GCMs = cell(num_subj, 1);
model_files = cell(num_subj, 1);

for i = 1:num_subj

    model_files{i} = fullfile( ...
        input_path, ...
        [name_prefix subids{i} name_suffix]);

    fprintf( ...
        'Loading DCM %d/%d: %s\n', ...
        i, num_subj, model_files{i});

    if ~isfile(model_files{i})
        error( ...
            'Subject-level DCM model does not exist: %s', ...
            model_files{i});
    end

    S = load(model_files{i});

    if isfield(S, 'curr_DCM')
        GCMs{i,1} = S.curr_DCM;
    elseif isfield(S, 'DCM')
        GCMs{i,1} = S.DCM;
    else
        error( ...
            'No curr_DCM or DCM variable was found in %s', ...
            model_files{i});
    end
end

% ------------------------------------------------------------
% Construct and estimate one-group PEB
% ------------------------------------------------------------

M = struct();

M.X     = ones(num_subj, 1);
M.Q     = 'single';
M.alpha = 1;
M.beta  = 16;
M.hE    = 0;
M.hC    = 1/16;
M.bmr   = 'true';
M.gamma = 0;

fprintf('\nEstimating one-group PEB model...\n');

[PEB, DCMs] = spm_dcm_peb(GCMs, M, field);

fprintf('Performing Bayesian model reduction and averaging...\n');

[BMA, BRM] = spm_dcm_peb_bmc(PEB);

if isempty(DCMs) || ~isfield(DCMs{1}, 'Y') || ...
        ~isfield(DCMs{1}.Y, 'name')
    error('Node names could not be obtained from the estimated DCMs.');
end

nodes_names = DCMs{1}.Y.name;
num_nodes = numel(nodes_names);

fprintf('Number of network nodes: %d\n', num_nodes);

% ------------------------------------------------------------
% Reconstruct the posterior BMA A matrix
% ------------------------------------------------------------

if ~isfield(BMA, 'Ep') || isempty(BMA.Ep)
    error('BMA does not contain posterior expectations in BMA.Ep.');
end

if ~isfield(DCMs{1}, 'M') || ~isfield(DCMs{1}.M, 'pE')
    error('The first DCM does not contain the prior structure DCM.M.pE.');
end

% PEB.Pind0 maps the parameters represented at the PEB level back to
% their positions in the complete first-level DCM parameter vector.
if isfield(PEB, 'Pind0') && ~isempty(PEB.Pind0)
    parameter_indices = PEB.Pind0(:);
elseif isfield(PEB, 'Pind') && ~isempty(PEB.Pind)
    parameter_indices = PEB.Pind(:);
else
    error('PEB does not contain Pind0 or Pind parameter indices.');
end

% The present model has one second-level effect: the group intercept.
% Retain the first column if BMA.Ep is stored as a matrix.
if isvector(BMA.Ep)
    bma_effect = full(BMA.Ep(:));
else
    bma_effect = full(BMA.Ep(:,1));
end

fprintf('\n===== BMA PARAMETER RECONSTRUCTION =====\n');
fprintf('Number of BMA parameters:       %d\n', numel(bma_effect));
fprintf('Number of mapped DCM parameters:%d\n', numel(parameter_indices));
fprintf('Full DCM parameter-vector size: %d\n', ...
    numel(spm_vec(DCMs{1}.M.pE)));

if numel(bma_effect) ~= numel(parameter_indices)
    error([ ...
        'BMA/PEB parameter mismatch: BMA.Ep contains %d values, ' ...
        'but PEB maps %d parameters into the first-level DCM.'], ...
        numel(bma_effect), numel(parameter_indices));
end

% Begin with the complete first-level prior expectation. Replace only
% the parameters represented in the PEB with their BMA estimates.
full_parameter_vector = spm_vec(DCMs{1}.M.pE);

if any(parameter_indices < 1) || ...
        any(parameter_indices > numel(full_parameter_vector))
    error([ ...
        'PEB parameter indices exceed the complete DCM parameter ' ...
        'vector. Maximum index is %d, vector length is %d.'], ...
        max(parameter_indices), numel(full_parameter_vector));
end

full_parameter_vector(parameter_indices) = bma_effect;

% Convert the complete vector back into the original DCM parameter
% structure and extract the endogenous connectivity matrix.
bma_parameters = spm_unvec( ...
    full_parameter_vector, ...
    DCMs{1}.M.pE);

if ~isfield(bma_parameters, 'A')
    error('Reconstructed BMA parameter structure does not contain A.');
end

A_bma = full(bma_parameters.A);

if ~ismatrix(A_bma)
    error('The reconstructed BMA A parameter is not a two-dimensional matrix.');
end

if ~isequal(size(A_bma), [num_nodes, num_nodes])
    error([ ...
        'Unexpected BMA A-matrix dimensions: %dx%d; ' ...
        'expected %dx%d.'], ...
        size(A_bma,1), size(A_bma,2), ...
        num_nodes, num_nodes);
end

if any(~isfinite(A_bma(:)))
    error('The reconstructed BMA A matrix contains NaN or Inf values.');
end

fprintf('Reconstructed BMA A-matrix size: %dx%d\n', ...
    size(A_bma,1), size(A_bma,2));


% ------------------------------------------------------------
% Prepare result structure
% ------------------------------------------------------------

out = struct();

out.PEB          = PEB;
out.BMA          = BMA;
out.BRM          = BRM;
out.DCMs         = DCMs;
out.nodes_names  = nodes_names;
out.net_label    = net_label;
out.subids       = subids;
out.model_files  = model_files;
out.A_bma        = A_bma;
out.design_matrix = M.X;
out.field        = field;

% ------------------------------------------------------------
% Save the MATLAB result
% ------------------------------------------------------------

output_path = fullfile(root_ds, 'peb_results', net_label);

onegroup_file = fullfile( ...
    output_path, ...
    sprintf('PEB_onegroup_results_%s.mat', net_label));

fprintf('\n===== ONE-GROUP OUTPUT CHECK =====\n');
fprintf('MATLAB working directory: %s\n', pwd);
fprintf('Output directory:         %s\n', output_path);
fprintf('MATLAB output file:       %s\n', onegroup_file);
fprintf( ...
    'Directory exists before mkdir: %d\n', ...
    isfolder(output_path));

% Create the directory unconditionally immediately before saving.
[mkdir_ok, mkdir_msg, mkdir_msgid] = mkdir(output_path);

fprintf('mkdir status:              %d\n', mkdir_ok);
fprintf('mkdir message:             %s\n', mkdir_msg);
fprintf('mkdir message identifier:  %s\n', mkdir_msgid);
fprintf( ...
    'Directory exists after mkdir:  %d\n', ...
    isfolder(output_path));

if ~mkdir_ok || ~isfolder(output_path)
    error( ...
        'Unable to create PEB output directory "%s": %s [%s]', ...
        output_path, mkdir_msg, mkdir_msgid);
end

fprintf('Saving one-group PEB result:\n%s\n', onegroup_file);

save(onegroup_file, 'out', '-v7.3');

if ~isfile(onegroup_file)
    error( ...
        'One-group PEB result was not created: %s', ...
        onegroup_file);
end

% ------------------------------------------------------------
% Save the posterior BMA A matrix
% ------------------------------------------------------------

bma_file = fullfile( ...
    output_path, ...
    sprintf('bma_A_%s_Intercept.csv', net_label));

% Verify the directory again immediately before the CSV write.
[mkdir_ok, mkdir_msg, mkdir_msgid] = mkdir(output_path);

if ~mkdir_ok || ~isfolder(output_path)
    error( ...
        ['Unable to prepare the one-group PEB output directory ' ...
         'before writing the CSV "%s": %s [%s]'], ...
        output_path, mkdir_msg, mkdir_msgid);
end

fprintf('Saving one-group BMA matrix:\n%s\n', bma_file);

writematrix(A_bma, bma_file);

if ~isfile(bma_file)
    error( ...
        'One-group BMA matrix was not created: %s', ...
        bma_file);
end

fprintf('\nOne-group PEB analysis completed successfully.\n');
fprintf('MATLAB result: %s\n', onegroup_file);
fprintf('BMA A matrix:  %s\n', bma_file);

end
