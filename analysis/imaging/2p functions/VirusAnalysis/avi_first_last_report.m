function avi_first_last_report(inputDir, outPdf, recursive)
%AVI_FIRST_LAST_REPORT  Mean image of first/last 10 frames of each .avi -> PDF.
%
%   avi_first_last_report(inputDir)
%   avi_first_last_report(inputDir, outPdf)
%   avi_first_last_report(inputDir, outPdf, recursive)
%
%   For every .avi in inputDir, computes the mean image of the first 10
%   frames and of the last 10 frames, and writes one landscape page per
%   video to a PDF: first-10 mean on the left, last-10 mean on the right,
%   with each image's brightness (mean pixel value) listed underneath.
%
%   inputDir  - folder to search
%   outPdf    - output PDF path (default: <inputDir>/avi_mean_images.pdf)
%   recursive - true to also search subfolders (default: false)
%
%   Requires MATLAB R2020a or newer (uses exportgraphics).
%
%   Display note: each pair of images is shown on a shared intensity scale
%   (min to max across both), so differences in brightness between the
%   first and last frames are visible. The printed brightness values are
%   always the raw mean pixel value of the mean image, averaged over all
%   pixels (and over color channels, if the video is RGB).

    nFramesToAvg = 10;

    if nargin < 1 || isempty(inputDir), inputDir = uigetdir(pwd, 'Select folder with .avi files'); end
    if isequal(inputDir, 0), return; end
    if nargin < 2 || isempty(outPdf),   outPdf = fullfile(inputDir, 'avi_mean_images.pdf'); end
    if nargin < 3 || isempty(recursive), recursive = false; end

    % ---- find files --------------------------------------------------
    if recursive
        files = dir(fullfile(inputDir, '**', '*.avi'));
    else
        files = dir(fullfile(inputDir, '*.avi'));
    end
    files = files(~[files.isdir]);
    if isempty(files)
        warning('No .avi files found in %s', inputDir);
        return;
    end
    fprintf('Found %d .avi file(s).\n', numel(files));

    if exist(outPdf, 'file'), delete(outPdf); end  % we append page by page

    % ---- landscape letter-sized figure (11 x 8.5 in) -------------------
    fig = figure('Visible', 'off', 'Color', 'w', 'Units', 'inches', ...
                 'Position', [1 1 11 8.5], 'PaperUnits', 'inches', ...
                 'PaperSize', [11 8.5], 'PaperPosition', [0 0 11 8.5], ...
                 'PaperOrientation', 'landscape');
    cleanup = onCleanup(@() close(fig));

    nWritten = 0;
    for k = 1:numel(files)
        fpath = fullfile(files(k).folder, files(k).name);
        fprintf('[%d/%d] %s\n', k, numel(files), fpath);

        try
            v = VideoReader(fpath);
            nTotal = v.NumFrames;
            n = min(nFramesToAvg, nTotal);

            firstFrames = read(v, [1 n]);
            lastFrames  = read(v, [nTotal-n+1 nTotal]);

            firstMean = mean(double(firstFrames), 4);
            lastMean  = mean(double(lastFrames),  4);

            % full-scale value of the native data type (for % of range)
            cls = class(firstFrames);
            if isinteger(firstFrames), fullScale = double(intmax(cls));
            else,                      fullScale = 1; end

            firstBright = mean(firstMean(:));
            lastBright  = mean(lastMean(:));
        catch ME
            warning('Skipping %s: %s', fpath, ME.message);
            continue;
        end

        % shared display range for the pair
        lo = min([firstMean(:); lastMean(:)]);
        hi = max([firstMean(:); lastMean(:)]);
        if hi <= lo, hi = lo + 1; end
        scaleImg = @(im) min(max((im - lo) ./ (hi - lo), 0), 1);

        % ---- draw page --------------------------------------------------
        clf(fig);

        annotation(fig, 'textbox', [0.03 0.90 0.94 0.07], ...
            'String', files(k).name, 'Interpreter', 'none', ...
            'EdgeColor', 'none', 'HorizontalAlignment', 'center', ...
            'FontSize', 16, 'FontWeight', 'bold');
        annotation(fig, 'textbox', [0.03 0.865 0.94 0.04], ...
            'String', sprintf('%d x %d px, %d frames total, averaging %d frames each', ...
                v.Width, v.Height, nTotal, n), ...
            'EdgeColor', 'none', 'HorizontalAlignment', 'center', 'FontSize', 10);

        panels = {firstMean, firstBright, sprintf('First %d frames (1-%d)', n, n); ...
                  lastMean,  lastBright,  sprintf('Last %d frames (%d-%d)', n, nTotal-n+1, nTotal)};
        xpos = [0.05 0.52];
        for p = 1:2
            ax = axes(fig, 'Position', [xpos(p) 0.22 0.43 0.62]); %#ok<LAXES>
            imshow(scaleImg(panels{p,1}), 'Parent', ax);
            if size(panels{p,1}, 3) == 1, colormap(ax, gray); end
            title(ax, panels{p,3}, 'FontSize', 13);
            text(ax, 0.5, -0.04, ...
                sprintf('Brightness (mean pixel value): %.2f  (%.1f%% of full scale)', ...
                    panels{p,2}, 100 * panels{p,2} / fullScale), ...
                'Units', 'normalized', 'HorizontalAlignment', 'center', ...
                'VerticalAlignment', 'top', 'FontSize', 12, 'Clipping', 'off');
        end

        exportgraphics(fig, outPdf, 'Append', true, 'Resolution', 200);
        nWritten = nWritten + 1;
    end

    fprintf('Done. %d page(s) written to %s\n', nWritten, outPdf);
end