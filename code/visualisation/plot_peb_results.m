function plot_peb_results(results_root, net_label, varargin)
% ------------------------------------------------------------
% Visualise PEB connectivity results
%
% plot_peb_results(results_root, net_label)
%
% Example:
% plot_peb_results('peb_results','emdn')
% ------------------------------------------------------------

p = inputParser;
p.addParameter('PpThresh',0.95,@isscalar);
p.addParameter('SaveFigures',true,@islogical);
p.parse(varargin{:});
opt = p.Results;

fprintf('\n=== PEB VISUALISATION: %s ===\n', net_label);

%% ------------------------------------------------------------
% Paths
%% ------------------------------------------------------------
resdir = fullfile(results_root);

group_file = fullfile(resdir,...
    sprintf('PEB_group_results_%s.mat',net_label));

one_file = fullfile(resdir,...
    sprintf('PEB_onegroup_results_%s.mat',net_label));

assert(isfile(group_file),'Missing %s',group_file);
assert(isfile(one_file),'Missing %s',one_file);

%% ------------------------------------------------------------
% Load results
%% ------------------------------------------------------------
Sg = load(group_file);   % covariate model
So = load(one_file);     % intercept-only

PEB = Sg.PEB;
BMA = Sg.BMA;

%% ------------------------------------------------------------
% Infer network size
%% ------------------------------------------------------------
n_params = size(PEB.Ep,1);
n_nodes = round(sqrt(n_params));

fprintf('Detected %d nodes\n', n_nodes);

reshapeA = @(x) reshape(x,n_nodes,n_nodes);

%% ------------------------------------------------------------
% Regressor names
%% ------------------------------------------------------------
reg_names = {'Intercept','Age','Sex'};
n_reg = size(PEB.Ep,2);

reg_names = reg_names(1:n_reg);

%% ------------------------------------------------------------
% Plot each regressor
%% ------------------------------------------------------------
for r = 1:n_reg

    fprintf('Plotting %s...\n',reg_names{r});

    A = reshapeA(PEB.Ep(:,r));
    PP = reshapeA(BMA.Pp);

    sigmask = PP > opt.PpThresh;

    %% -------- Figure ----------
    fig = figure('Color','w','Position',[100 100 900 400]);

    % Effect size
    subplot(1,2,1)
    imagesc(A)
    axis square
    colorbar
    title(sprintf('%s — Effect size (Hz)',reg_names{r}))
    xlabel('To'); ylabel('From')
    caxis(max(abs(A(:)))*[-1 1])

    % Significant connections
    subplot(1,2,2)
    imagesc(A .* sigmask)
    axis square
    colorbar
    title(sprintf('Pp > %.2f',opt.PpThresh))
    xlabel('To'); ylabel('From')
    caxis(max(abs(A(:)))*[-1 1])

    sgtitle(sprintf('PEB results — %s (%s)',...
        net_label,reg_names{r}));

    %% Save
    if opt.SaveFigures
        outpng = fullfile(resdir,...
            sprintf('PEB_%s_%s.png',net_label,reg_names{r}));
        exportgraphics(fig,outpng,'Resolution',300);
    end

    close(fig)

end

fprintf('✓ Visualisation finished\n');
end
