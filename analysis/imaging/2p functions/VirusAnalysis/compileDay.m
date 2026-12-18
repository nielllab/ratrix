function compileDay(topFolder, includeRawNote, aviParams)
%% compileDay
% One command for the end-of-day compile. Runs all of these on a folder and
% all of its subfolders, and puts every output into the top folder:
%
%   1) export_mat_notes      -> MatFileInfoNotes_<session>.pdf / .xlsx
%                               (the .mat files from the top folder and ALL
%                               subfolders are read together, so a session
%                               split across folders still gets one PDF and
%                               one Excel file)
%   2) compileAcqSummaries   -> CompiledSummaries_<folder>.pdf
%                               (run once for every folder that contains
%                               summary PDFs; each folder gets its own
%                               compiled PDF, named after the folder, so
%                               nothing is overwritten)
%   3) sbx2stack_multichan   -> <channel> .tif stacks, run on every .sbx file
%                               in the "zstacks" subfolder of the top folder
%                               (the tifs are saved next to the .sbx files, in
%                               the zstacks folder; existing tifs are overwritten)
%   4) avi movies            -> <name>_FULL.avi for every .sbx file in the TOP
%                               folder only (not zstacks or other subfolders);
%                               files that already have a _FULL.avi are skipped.
%                               The avi settings are asked for at the START, so
%                               everything after that can run unattended.
%
% Usage:
%   compileDay                          % folder picker
%   compileDay('D:\data\111326')        % top folder of the day
%   compileDay('D:\data\111326', true)  % also print the raw note under each
%                                       % entry in the MatFileInfoNotes PDF
%   compileDay('D:\data\111326', false, [4 4 30 1])
%                                       % give the avi settings in advance instead of
%                                       % being asked: [spatialBin temporalBin framerate alignData]
%
% As before, the summary PDFs and the *_000_NNN.mat files that go with them
% need to be in the same folder (compileAcqSummaries reads the usernotes from
% the .mat file sitting next to the PDF).
%
% The original functions are included below in this file, so this is the only
% file you need. Steps 3 and 4 also need your Scanbox functions on the Matlab
% path (sbxread; readAlign2p_sbx, downsamplebin and mat2im). If one step
% fails, the error is printed and the other steps still run.

if nargin < 1 || isempty(topFolder)
    topFolder = uigetdir(pwd, 'Top folder (its subfolders are included too)');
    if isequal(topFolder, 0), return; end
end
if nargin < 2 || isempty(includeRawNote), includeRawNote = false; end

[ok, info] = fileattrib(topFolder);
if ~ok || ~isstruct(info) || ~info.directory
    error('compileDay:badFolder', 'Not a folder: %s', topFolder);
end
topFolder = regexprep(info.Name, '[\\/]+$', '');    % absolute path, no trailing slash
[~, topLeaf] = fileparts(topFolder);

%% ---- questions for step 4 (asked now so everything after this can run unattended) ----
sbxInTop = ~isempty(dir(fullfile(topFolder, '*.sbx')));
if sbxInTop
    if nargin >= 3 && numel(aviParams) == 4
        spatialBin = aviParams(1);  temporalBin = aviParams(2);
        movierate  = aviParams(3);  alignData   = aviParams(4);
    else
        fprintf('Settings for the avi movies (.sbx files in %s):\n', topFolder);
        spatialBin  = askNumber('avi spatial binning factor: ');
        temporalBin = askNumber('avi temporal binning factor: ');
        movierate   = askNumber('avi framerate :');
        alignData   = askNumber('avi align data? 0/1 :');
        fprintf('\n');
    end
end

% ---- the top folder plus every subfolder, at any depth ----
d = dir(fullfile(topFolder, '**', '*'));
folders = unique({d.folder});
folders = folders(~strcmpi(folders, topFolder));
folders = [{topFolder}, sort(folders)];
fprintf('compileDay: %s  (%d folder(s) including subfolders)\n\n', topFolder, numel(folders));

% ---- which folders have something to do? ----
matFolders = {};   pdfFolders = {};
for i = 1:numel(folders)
    if ~isempty(dir(fullfile(folders{i}, '*.mat'))), matFolders{end+1} = folders{i}; end %#ok<AGROW>
    if hasSummaryPdfs(folders{i}),                   pdfFolders{end+1} = folders{i}; end %#ok<AGROW>
end

problems = {};


%% ---- step 1: notes from the .mat files (PDF + Excel in the top folder) ----
fprintf('=== Step 1: export_mat_notes ===\n');
if isempty(matFolders)
    fprintf('No .mat files found, skipping.\n');
else
    notesFolders = [{topFolder}, matFolders(~strcmpi(matFolders, topFolder))];  % top folder first = output folder
    try
        export_mat_notes(notesFolders, includeRawNote);
    catch ME
        fprintf('export_mat_notes FAILED: %s\n', ME.message);
        problems{end+1} = ['export_mat_notes: ' ME.message];
    end
end

%% ---- step 2: compiled summary PDFs (one per folder, saved in the top folder) ----
fprintf('\n=== Step 2: compileAcqSummaries ===\n');
if isempty(pdfFolders)
    fprintf('No summary PDFs found, skipping.\n');
elseif isempty(findGhostscript())
    msg = 'Could not find Ghostscript (gswin64c / gswin32c / gs). Install it or add it to the PATH.';
    fprintf('SKIPPED: %s\n', msg);
    problems{end+1} = ['compileAcqSummaries: ' msg];
else
    usedNames = {};
    for i = 1:numel(pdfFolders)
        f = pdfFolders{i};
        if strcmpi(f, topFolder)
            tag = topLeaf;
        else
            tag = f(numel(topFolder)+2:end);          % path below the top folder
        end
        tag = regexprep(tag, '[^\w\-]', '_');           % "sub1\sub2" -> "sub1_sub2"
        base = tag;  n = 1;
        while any(strcmpi(usedNames, tag))              % keep names unique
            n = n + 1;  tag = sprintf('%s_%d', base, n);
        end
        usedNames{end+1} = tag; %#ok<AGROW>
        outFile = fullfile(topFolder, ['CompiledSummaries_' tag '.pdf']);

        fprintf('\n--- %s ---\n', f);
        try
            compileAcqSummaries(f, outFile);
        catch ME
            fprintf('compileAcqSummaries FAILED in %s: %s\n', f, ME.message);
            problems{end+1} = [f ': ' ME.message]; %#ok<AGROW>
        end
    end
end

%% ---- step 3: z-stack tifs from the .sbx files in <top folder>\zstacks ----
fprintf('\n=== Step 3: sbx2stack_multichan (zstacks folder) ===\n');
zFolder = fullfile(topFolder, 'zstacks');
if exist(zFolder, 'dir') ~= 7
    fprintf('No "zstacks" folder in %s, skipping.\n', topFolder);
elseif isempty(dir(fullfile(zFolder, '*.sbx')))
    fprintf('No .sbx files in %s, skipping.\n', zFolder);
elseif exist('sbxread', 'file') == 0
    msg = 'sbxread (Scanbox) is not on the Matlab path.';
    fprintf('SKIPPED: %s\n', msg);
    problems{end+1} = ['sbx2stack_multichan: ' msg];
else
    sbxFiles = dir(fullfile(zFolder, '*.sbx'));
    startDir = pwd;
    returnToStart = onCleanup(@() cd(startDir)); %#ok<NASGU>
    cd(zFolder);      % sbxread and the tif output both work relative to the current folder
    for i = 1:numel(sbxFiles)
        [~, stackName] = fileparts(sbxFiles(i).name);
        fprintf('\n--- %s  (%d of %d) ---\n', stackName, i, numel(sbxFiles));
        if exist([stackName '.mat'], 'file') ~= 2
            msg = sprintf('no %s.mat next to %s.sbx, skipped', stackName, stackName);
            fprintf('%s\n', msg);
            problems{end+1} = ['sbx2stack_multichan: ' msg]; %#ok<AGROW>
            continue
        end
        try
            sbx2stack_multichan(stackName);
        catch ME
            fprintf('sbx2stack_multichan FAILED on %s: %s\n', stackName, ME.message);
            problems{end+1} = [stackName ': ' ME.message]; %#ok<AGROW>
        end
    end
    cd(startDir);
end

%% ---- step 4: avi movies from the .sbx files in the TOP folder (not zstacks) ----
fprintf('\n=== Step 4: avi movies (.sbx files in the top folder) ===\n');
if ~sbxInTop
    fprintf('No .sbx files in %s, skipping.\n', topFolder);
else
    needed  = {'readAlign2p_sbx', 'downsamplebin', 'mat2im'};
    missing = needed(cellfun(@(n) exist(n, 'file') == 0, needed));
    if ~isempty(missing)
        msg = ['not on the Matlab path: ' strjoin(missing, ', ')];
        fprintf('SKIPPED: %s\n', msg);
        problems{end+1} = ['avi movies: ' msg];
    else
        try
            failedMovies = makeAviMovies(topFolder, spatialBin, temporalBin, movierate, alignData);
            problems = [problems, failedMovies];
        catch ME
            fprintf('avi movies FAILED: %s\n', ME.message);
            problems{end+1} = ['avi movies: ' ME.message];
        end
    end
end

%% ---- wrap up ----
fprintf('\n=== compileDay finished. Outputs are in %s ===\n', topFolder);
if ~isempty(problems)
    fprintf('Problems (%d):\n', numel(problems));
    fprintf('  %s\n', problems{:});
end
end


function tf = hasSummaryPdfs(folder)
% true if the folder has PDFs that compileAcqSummaries would read, i.e. not
% the files this tool itself writes (CompiledSummaries*, MatFileInfoNotes_*).
p = dir(fullfile(folder, '*.pdf'));
if isempty(p), tf = false; return; end
tf = any(~startsWith({p.name}, {'CompiledSummaries', 'MatFileInfoNotes_'}, 'IgnoreCase', true));
end


function v = askNumber(prompt)
% ask until a single number is typed
v = [];
while ~(isnumeric(v) && isscalar(v))
    v = input(prompt);
end
end


function failed = makeAviMovies(folder, spatialBin, temporalBin, movierate, alignData)
% Your avi-making code, run on the .sbx files in one folder. It works in the
% current folder, so this switches into "folder" and back afterwards.
% Changes from the original: the settings come in as arguments instead of
% input() prompts, the outer timer uses tStart, and failures are returned.
failed = {};
startDir = pwd;
returnToStart = onCleanup(@() cd(startDir)); %#ok<NASGU>
cd(folder);

fullMovie = 1;

tStart = tic;

d = dir('*.sbx');
for i=1:length(d)
    fn = strtok(d(i).name,'.');
    try

        avifname = [fn '_FULL.avi'];
        if ~exist(avifname,'file')
            sprintf('making %s',avifname)

            %%% read in sbx data and perform motion correction (if not already done)
            display('reading data')
            tic
            showImages=1;

            [img framerate] = readAlign2p_sbx(fn,alignData,showImages);
            toc


            %%% spatial downsampling
            display('resizing')
            tic
            img = imresize(img,1/spatialBin,'box');
            toc

            %%% temporal binning, to improve SNR before interpolation
            %%% a gaussian temporal filter might be better, but slow!
            display('temporal downsampling')
            binsize=temporalBin;
            downsampleLength = binsize*floor(size(img,3)/binsize);
            tic
            img= downsamplebin(img(:,:,1:downsampleLength),3,binsize)/binsize;  %%% downsamplebin based on patick mineault's code
            toc

            dimg = img(5:5:end,5:5:end,5:5:end);
            figure
            hist(dimg(:),100); hold on
            lb = 0.5*prctile(dimg(:),1); ub = 1.5*prctile(dimg(:),99.9)
            plot(lb,0,'g*'); plot(ub,0,'g*');
            figure
            mn = mean(img,3);
            imshow(mat2im(mn,gray,[lb ub]));
            title(fn);

            if fullMovie
                display('writing movie')
                vid = VideoWriter(avifname);
                vid.FrameRate = movierate;
                open(vid);
                for f = 1:size(img,3)
                    frame = mat2gray(img(:,:,f), [lb ub]);   % scales to 0-1, clips outside [lb ub]
                    writeVideo(vid, frame);
                end
                close(vid);
            end


        else
            sprintf('already made %s',avifname)
        end
    catch ME
        fprintf('couldnt make movie: %s\n', ME.message);
        disp(getReport(ME));
        failed{end+1} = [fn ' avi: ' ME.message]; %#ok<AGROW>
    end

end

toc(tStart)
cd(startDir);
end


%% ========================================================================
%% compileAcqSummaries (original; one line added to ignore this tool's own PDFs)
%% ========================================================================

function compileAcqSummaries(pdfFolder, outFile)
%% compileAcqSummaries
% Goes through every summary PDF in a folder (the PDFs written by
% sutterOctoNeural), pulls selected pages out of each one, and compiles them
% into ONE landscape page per acquisition in a single output PDF.
%
% Each output page has
%     - a header: acquisition number (from "Acq<number>" in the file name)
%       and the stimulus type
%     - the PDF file name in small print
%     - the contents of info.usernotes from the matching .mat file
%       (*_000_NNN.mat in the same folder, e.g. _000_004.mat for Acq4)
%     - a top row of images
%     - a bottom row of images (optionally split into labeled quadrants)
%
% The stimulus type (used only for the header text) is found from a phrase in
% the PDF file name. See "stimConfig" below.
%
% Which PDF pages are pulled is NOT hard-coded. The summary PDFs have a
% different number of pages for every acquisition (extra pages per cluster,
% one page per cell image, ...), so fixed page numbers only worked for some
% files. Instead every page's text is read and the pages are found by what
% they contain:
%     top row    : first page ("baseline (median) img"), the page titled
%                  "mean trace for each repeat", and the page titled
%                  "selected traces based on dF"
%     bottom row : after the "correlation across cells after clustering"
%                  page, each page of small trace plots ("10 20 30" x-axis)
%                  together with the page of image tiles directly before it
%                  (image tiles, traces, image tiles, traces)
%
% 6x4 normal: the bottom row is split into two labeled quadrants. The first
% four (image tiles, traces) pairs found after the correlation page are used:
% the first two pairs go in the left quadrant (OFF), the next two in the right
% quadrant (ON), each pair stacked with the image tiles above the traces.
%
% Exception: a stimulus type can be given fixed page numbers in stimConfig
% (fixedTop / fixedBottom). "8waygratings" does this: top row = pages 1, 15, 19
% and bottom row = pages 40-43. Fixed pages are not used for PDFs with
% "sidebandsub" in the name (their pages are shifted), which keep using the
% content-based search above.
%
% Usage:
%     compileAcqSummaries                      % asks for the folder
%     compileAcqSummaries('D:\pdfs')           % output = D:\pdfs\CompiledSummaries.pdf
%     compileAcqSummaries('D:\pdfs','D:\out\all.pdf')
%
% Pages are ordered by acquisition number.
% Requires Ghostscript (you already use it for ps2pdf). Each page is printed
% with print -dpdf onto a landscape letter page and the pages are merged with
% Ghostscript.

%% ---------------- settings ----------------
dpi     = 200;    % resolution used to rasterize the PDF pages
cropPad = 6;      % pixels of white margin kept around each cropped image
maxNoteChars = 700;   % usernotes longer than this are cut off with "..."

% Text that identifies the pages to pull (compared after collapsing white space)
topMarkers = {'baseline (median) img', ...          % top row, left
              'mean trace for each repeat', ...     % top row, middle
              'selected traces based on dF'};       % top row, right
anchorMarker = 'correlation across cells after clustering';  % bottom row starts after this page
traceMarker  = '10 20 30';    % x-axis labels of the small trace-plot pages
nBottomPairs = 2;             % how many (image tiles + traces) pairs to pull

% Each stimulus type lists the phrases that identify it in the PDF file name
% (only used for the page header). Types are checked in order, and the first
% one with a matching phrase wins.
% Optional fixedTop / fixedBottom = PDF page numbers to use instead of the
% content-based search (leave empty to search by content).
% Optional quadrants = labels for a bottom row split into labeled quadrants,
% left to right; each quadrant takes two (image tiles + traces) pairs, stacked.
stimConfig = struct('patterns', {}, 'label', {}, 'fixedTop', {}, 'fixedBottom', {}, 'quadrants', {});

stimConfig(1).patterns = {'6x4darkmode'};
stimConfig(1).label    = '6x4 dark mode';

% "6x4normal", or just "6x4" followed by an underscore ("6x4_")
stimConfig(2).patterns = {'6x4normal', '6x4_'};
stimConfig(2).label    = '6x4 normal';
% left quadrant = OFF, right quadrant = ON (the order the figures are
% generated in sutterOctoNeural: OFF spots first, then ON spots).
% Swap the labels here if that ever changes.
stimConfig(2).quadrants = {'OFF', 'ON'};

stimConfig(3).patterns    = {'8waygratings'};
stimConfig(3).label       = '8 way gratings';
stimConfig(3).fixedTop    = [1 15 19];        % top row, left to right
stimConfig(3).fixedBottom = [40 41 42 43];    % bottom row, left to right
%% -----------------------------------------

if nargin < 1 || isempty(pdfFolder)
    pdfFolder = uigetdir(pwd, 'Folder containing the summary PDFs');
    if isequal(pdfFolder, 0), return; end
end
if nargin < 2 || isempty(outFile)
    outFile = fullfile(pdfFolder, 'CompiledSummaries.pdf');
end

gs = findGhostscript();
if isempty(gs)
    error('Could not find Ghostscript (gswin64c / gswin32c / gs). Install it or add it to the PATH.');
end

files = dir(fullfile(pdfFolder, '*.pdf'));
[~, outName, outExt] = fileparts(outFile);
files = files(~strcmpi({files.name}, [outName outExt]));   % don't read our own output
% also ignore the PDFs written by compileDay / export_mat_notes (they may sit in this folder)
files = files(~startsWith({files.name}, {'CompiledSummaries', 'MatFileInfoNotes_'}, 'IgnoreCase', true));
if isempty(files)
    error('No PDF files found in %s', pdfFolder);
end

% order by acquisition number (ties keep alphabetical order)
acqNums = inf(1, numel(files));
for f = 1:numel(files)
    tok = regexp(files(f).name, 'Acq(\d+)', 'tokens', 'once');
    if ~isempty(tok), acqNums(f) = str2double(tok{1}); end
end
[~, order] = sort(acqNums);
files = files(order);  acqNums = acqNums(order);

if exist(outFile, 'file') == 2, delete(outFile); end
tmpDir = tempname; mkdir(tmpDir);
cleanupObj = onCleanup(@() rmdir(tmpDir, 's')); %#ok<NASGU>
accFile = fullfile(tmpDir, 'compiled_tmp.pdf');   % pages are merged into this file

figW = 1100; figH = 850;       % 11 x 8.5 landscape aspect (small enough to fit any screen)
nDone = 0;
for f = 1:numel(files)
    name = files(f).name;
    pdfFile = fullfile(pdfFolder, name);

    % ---- which layout for this stimulus type? ----
    row = 0;
    for k = 1:numel(stimConfig)
        if any(contains(lower(name), lower(stimConfig(k).patterns)))
            row = k; break;
        end
    end
    if row == 0
        fprintf('SKIPPED (no stimulus type in stimConfig matches): %s\n', name);
        continue
    end
    cfg = stimConfig(row);
    if isinf(acqNums(f)), acqStr = '?'; else, acqStr = sprintf('%d', acqNums(f)); end

    fprintf('Processing %s  (Acq %s, %s)\n', name, acqStr, cfg.label);
    fig = [];
    try
        % ---- user notes from the matching .mat file ----
        [noteLines, noteFound] = getUserNotes(pdfFolder, acqNums(f), maxNoteChars);

        % ---- find the pages to use from their content ----
        pageTexts = getPageTexts(gs, pdfFile, tmpDir);
        isSideband = contains(lower(name), 'sidebandsub');
        useFixed = ~isempty(cfg.fixedTop) && ~isempty(cfg.fixedBottom) && ~isSideband;
        if useFixed
            topPages    = cfg.fixedTop;
            bottomPages = cfg.fixedBottom;
            checkFixedPages(pageTexts, topPages, topMarkers);
            how = 'fixed pages';
        else
            nPairs = nBottomPairs;
            if ~isempty(cfg.quadrants), nPairs = 2 * numel(cfg.quadrants); end
            [topPages, bottomPages] = resolvePages(pageTexts, topMarkers, ...
                anchorMarker, traceMarker, nPairs);
            how = 'found by content';
        end
        fprintf('  top pages: %s | bottom pages: %s  (%s)\n', ...
            mat2str(topPages), mat2str(bottomPages), how);
        cfg.top = struct('label', '', 'cols', {num2cell(topPages)});
        if ~isempty(cfg.quadrants) && ~useFixed
            cfg.bottom = buildQuadrants(bottomPages, cfg.quadrants);
        else
            cfg.bottom = struct('label', '', 'cols', {num2cell(bottomPages)});
        end

        % ---- rasterize every page this layout needs ----
        imgs = containers.Map('KeyType', 'double', 'ValueType', 'any');
        imgs(0) = [];                                   % 0 = page not found
        allPages = unique([layoutPages(cfg.top), layoutPages(cfg.bottom)]);
        allPages = allPages(allPages > 0);
        for p = allPages
            imgs(p) = getPageImage(gs, pdfFile, p, dpi, cropPad, tmpDir);
        end

        % ---- build the landscape page ----
        fig = figure('Visible', 'off', 'Units', 'pixels', ...
            'Position', [30 30 figW figH], 'Color', 'w');
        % Use the figure's real size for the layout (Matlab shrinks figures
        % that are bigger than the screen, which can clip the export).
        pos = get(fig, 'Position');  curW = pos(3);  curH = pos(4);
        if abs(curW - figW) > 2 || abs(curH - figH) > 2
            fprintf('  NOTE: Matlab resized the figure to %dx%d px (asked for %dx%d).\n', ...
                round(curW), round(curH), figW, figH);
        end

        addText(fig, [0 0.950 1 0.045], sprintf('Acq %s  |  %s', acqStr, cfg.label), ...
            15, 'bold', [0 0 0], 'middle');
        addText(fig, [0 0.930 1 0.022], name, 7, 'normal', [0.4 0.4 0.4], 'middle');
        if noteFound
            addText(fig, [0.03 0.876 0.94 0.052], noteLines, 9.5, 'normal', [0 0 0], 'top');
        else
            addText(fig, [0.03 0.876 0.94 0.052], noteLines, 9, 'normal', [0.5 0.5 0.5], 'top');
        end

        % Top row: a little smaller, tucked up under the notes.
        placeBand(fig, cfg.top, imgs, [0.02 0.57 0.96 0.30], curW, curH);
        % Bottom row: a single row of panels needs little height, so it sits
        % right under the top row; stacked panels (6x4 normal) get more room.
        if stackDepth(cfg.bottom) > 1
            bottomBand = [0.02 0.05 0.96 0.49];
        else
            bottomBand = [0.02 0.26 0.96 0.30];
        end
        placeBand(fig, cfg.bottom, imgs, bottomBand, curW, curH);

        % print the whole figure onto one landscape letter page, then merge
        set(fig, 'PaperUnits', 'inches', 'PaperType', 'usletter', ...
            'PaperOrientation', 'landscape', 'PaperPositionMode', 'manual', ...
            'PaperPosition', [0 0 11 8.5]);
        pagePdf = fullfile(tmpDir, sprintf('page_%04d.pdf', nDone + 1));
        print(fig, pagePdf, '-dpdf', '-r200');
        close(fig);
        appendPdf(gs, accFile, pagePdf);
        delete(pagePdf);
        nDone = nDone + 1;
    catch ME
        if ~isempty(fig) && isgraphics(fig), close(fig); end
        fprintf('  FAILED on %s: %s\n', name, ME.message);
    end
end

if nDone > 0
    copyfile(accFile, outFile, 'f');
end
fprintf('Done. %d acquisition page(s) written to %s\n', nDone, outFile);
end


%% ===================== helper functions =====================

function addText(fig, pos, str, fontSize, weight, color, vAlign)
% Centered text box that stays exactly where it is placed.
annotation(fig, 'textbox', pos, 'String', str, 'EdgeColor', 'none', ...
    'HorizontalAlignment', 'center', 'VerticalAlignment', vAlign, ...
    'Interpreter', 'none', 'FontSize', fontSize, 'FontWeight', weight, ...
    'Color', color, 'FitBoxToText', 'off');
end


function [lines, found] = getUserNotes(folder, acqNum, maxChars)
% Read info.usernotes from the *_000_NNN.mat file for this acquisition.
% Returns a cell array of text lines (or a gray placeholder message).
found = false;
if isinf(acqNum)
    lines = {'(no acquisition number in file name, so no usernotes)'};
    return
end
matFiles = dir(fullfile(folder, sprintf('*_000_%03d.mat', acqNum)));
if isempty(matFiles)
    lines = {sprintf('(no *_000_%03d.mat file found for usernotes)', acqNum)};
    fprintf('  WARNING: %s\n', lines{1});
    return
end
if numel(matFiles) > 1
    fprintf('  NOTE: %d files match *_000_%03d.mat; using %s\n', ...
        numel(matFiles), acqNum, matFiles(1).name);
end
matPath = fullfile(folder, matFiles(1).name);
try
    S = load(matPath, 'info');
    v = S.info.usernotes;
    lines = notesToLines(v);
    if isempty(lines)
        lines = {'(usernotes empty)'};
        return
    end
    % cut off very long notes
    joined = strjoin(lines, ' / ');
    if numel(joined) > maxChars
        joined = [joined(1:maxChars) '...'];
        lines = {joined};
    end
    found = true;
catch ME
    lines = {sprintf('(could not read info.usernotes from %s)', matFiles(1).name)};
    fprintf('  WARNING: %s (%s)\n', lines{1}, ME.message);
end
end


function lines = notesToLines(v)
% Turn whatever is stored in usernotes (char, char matrix, string, cell,
% number) into a cell array of non-empty text lines.
if isstring(v)
    v = cellstr(v(:));
elseif ischar(v)
    v = cellstr(v);                       % one entry per row of a char matrix
elseif iscell(v)
    v = cellfun(@(x) char(string(x)), v(:), 'UniformOutput', false);
elseif isnumeric(v) || islogical(v)
    v = {num2str(v)};
else
    v = {'(usernotes in an unrecognized format)'};
end
lines = {};
for i = 1:numel(v)
    s = strrep(v{i}, char(13), '');
    parts = strsplit(s, char(10));        % split embedded line breaks
    for j = 1:numel(parts)
        t = strtrim(strrep(parts{j}, char(9), ' '));
        if ~isempty(t), lines{end+1} = t; end %#ok<AGROW>
    end
end
end


function texts = getPageTexts(gs, pdfFile, tmpDir)
% Text of every page of pdfFile (cell array, one entry per page, white space
% collapsed) using Ghostscript's txtwrite device.
txtDir = fullfile(tmpDir, 'txt');
if exist(txtDir, 'dir') == 7, rmdir(txtDir, 's'); end
mkdir(txtDir);
cmd = sprintf(['%s -dNOPAUSE -dBATCH -dQUIET -sDEVICE=txtwrite ' ...
    '-sOutputFile="%s" "%s"'], gs, fullfile(txtDir, 'pg_%05d.txt'), pdfFile);
[~, ~] = system(cmd);
d = dir(fullfile(txtDir, 'pg_*.txt'));
[~, o] = sort({d.name});  d = d(o);
texts = cell(1, numel(d));
for k = 1:numel(d)
    fid = fopen(fullfile(txtDir, d(k).name), 'r');
    t = fread(fid, '*char')';
    fclose(fid);
    texts{k} = strtrim(regexprep(t, '\s+', ' '));
end
rmdir(txtDir, 's');
end


function checkFixedPages(texts, topPages, topMarkers)
% Warn (but still go ahead) if the fixed top-row pages do not contain the
% titles they should, e.g. because this PDF has a different page order.
nPg = numel(texts);
for i = 1:numel(topPages)
    p = topPages(i);
    if p > nPg
        fprintf('  WARNING: fixed page %d is past the end of this PDF (%d pages)\n', p, nPg);
    elseif ~contains(texts{p}, topMarkers{i})
        fprintf('  WARNING: fixed page %d does not contain "%s"; this PDF may have a different page order\n', ...
            p, topMarkers{i});
    end
end
end


function groups = buildQuadrants(bottomPages, labels)
% Split bottomPages (image tiles, traces, image tiles, traces, ...) into one
% labeled group per label: 4 pages each, as two columns of (tiles over traces).
groups = struct('label', {}, 'cols', {});
for q = 1:numel(labels)
    b = bottomPages(4*(q-1) + (1:4));
    groups(q).label = labels{q};
    groups(q).cols  = {b(1:2), b(3:4)};
end
end


function [topPages, bottomPages] = resolvePages(texts, topMarkers, anchorMarker, traceMarker, nPairs)
% Work out which PDF pages to use from what is printed on them.
% 0 in the result means "not found".
nPg = numel(texts);

% ---- top row: first page containing each marker ----
topPages = zeros(1, numel(topMarkers));
for i = 1:numel(topMarkers)
    k = find(contains(texts, topMarkers{i}), 1, 'first');
    if ~isempty(k), topPages(i) = k; end
end
if topPages(1) == 0 && nPg >= 1, topPages(1) = 1; end   % baseline image is always page 1

% ---- bottom row: (image tiles, traces) pairs after the correlation page ----
anchor = find(contains(texts, anchorMarker), 1, 'first');
if isempty(anchor), anchor = 0; end
isTrace = contains(texts, traceMarker) & (1:nPg) > anchor;
tracePages = find(isTrace, nPairs, 'first');
bottomPages = zeros(1, 2*nPairs);
for j = 1:numel(tracePages)
    bottomPages(2*j-1) = tracePages(j) - 1;   % image tiles are the page right before
    bottomPages(2*j)   = tracePages(j);
end
if numel(tracePages) < nPairs
    fprintf('  WARNING: found only %d of %d trace page(s) after "%s"\n', ...
        numel(tracePages), nPairs, anchorMarker);
end
end


function n = stackDepth(groups)
% largest number of pages stacked in any one column of a list of groups
n = 1;
for g = 1:numel(groups)
    for c = 1:numel(groups(g).cols)
        n = max(n, numel(groups(g).cols{c}));
    end
end
end


function appendPdf(gs, accFile, newPdf)
% Add the one-page newPdf to the end of accFile (created if missing) using
% Ghostscript, without downsampling or re-compressing the images lossily.
if exist(accFile, 'file') ~= 2
    copyfile(newPdf, accFile, 'f');
    return
end
merged = [accFile '.new.pdf'];
cmd = sprintf(['%s -dBATCH -dNOPAUSE -dQUIET -sDEVICE=pdfwrite ' ...
    '-dAutoRotatePages=/None -dPDFSETTINGS=/prepress ' ...
    '-dDownsampleColorImages=false -dDownsampleGrayImages=false ' ...
    '-dAutoFilterColorImages=false -dColorImageFilter=/FlateEncode ' ...
    '-sOutputFile="%s" "%s" "%s"'], gs, merged, accFile, newPdf);
[st, msg] = system(cmd);
if st ~= 0 || exist(merged, 'file') ~= 2
    error('Ghostscript could not merge the pages: %s', msg);
end
movefile(merged, accFile, 'f');
end


function pages = layoutPages(groups)
% all PDF page numbers used by a list of groups
pages = [];
for g = 1:numel(groups)
    for c = 1:numel(groups(g).cols)
        pages = [pages, groups(g).cols{c}(:)']; %#ok<AGROW>
    end
end
end


function placeBand(fig, groups, imgs, band, figW, figH)
% Lay out one band (a row of groups) inside band = [x y w h] (normalized).
% Columns share the width equally across all groups; pages within a column
% are stacked top to bottom. A labeled group gets a caption and a thin box.
nCols = 0;
for g = 1:numel(groups), nCols = nCols + numel(groups(g).cols); end
colW = band(3) / nCols;
labelH = 0.035;
gapX = 0.008; gapY = 0.008;

x = band(1);
for g = 1:numel(groups)
    G = groups(g);
    groupW = numel(G.cols) * colW;
    innerH = band(4);
    if ~isempty(G.label)
        innerH = band(4) - labelH;
        addText(fig, [x, band(2) + innerH, groupW, labelH], G.label, ...
            13, 'bold', [0 0 0], 'middle');
        annotation(fig, 'rectangle', [x + 0.003, band(2), groupW - 0.006, band(4)], ...
            'Color', [0.75 0.75 0.75]);
    end
    for c = 1:numel(G.cols)
        pgs = G.cols{c};
        np = numel(pgs);
        cellH = innerH / np;
        xc = x + (c-1) * colW;
        for k = 1:np
            cellBox = [xc + gapX/2, band(2) + innerH - k*cellH + gapY/2, ...
                       colW - gapX, cellH - gapY];
            placeImage(fig, imgs(pgs(k)), pgs(k), cellBox, figW, figH);
        end
    end
    x = x + groupW;
end
end


function placeImage(fig, img, pageNum, cellBox, figW, figH)
% Put img inside cellBox (normalized), scaled to fit without distortion.
if isempty(img)
    if pageNum == 0, msg = 'page not found'; else, msg = sprintf('page %d not found', pageNum); end
    addText(fig, cellBox, msg, 9, 'normal', [0 0 0], 'middle');
    return
end
imgAR  = size(img, 2) / size(img, 1);                    % width / height
cellAR = (cellBox(3)*figW) / (cellBox(4)*figH);
if imgAR > cellAR           % limited by width
    w = cellBox(3);  h = (w*figW/imgAR) / figH;
else                        % limited by height
    h = cellBox(4);  w = (h*figH*imgAR) / figW;
end
x = cellBox(1) + (cellBox(3)-w)/2;
y = cellBox(2) + (cellBox(4)-h)/2;
ax = axes('Parent', fig, 'Units', 'normalized', 'Position', [x y w h]);
image(ax, img);
axis(ax, 'image'); axis(ax, 'off');
end


function img = getPageImage(gs, pdfFile, pageNum, dpi, pad, tmpDir)
% Rasterize one page with Ghostscript and crop away the white border.
% Returns [] if the page does not exist.
outPng = fullfile(tmpDir, sprintf('page_%d.png', pageNum));
if exist(outPng, 'file') == 2, delete(outPng); end
cmd = sprintf(['%s -dNOPAUSE -dBATCH -dQUIET -sDEVICE=png16m -r%d ' ...
    '-dTextAlphaBits=4 -dGraphicsAlphaBits=4 -dFirstPage=%d -dLastPage=%d ' ...
    '-sOutputFile="%s" "%s"'], gs, dpi, pageNum, pageNum, outPng, pdfFile);
[~, ~] = system(cmd);
if exist(outPng, 'file') ~= 2
    img = [];
    fprintf('  WARNING: could not render page %d of %s\n', pageNum, pdfFile);
    return
end
img = imread(outPng);
delete(outPng);

mask = any(img < 245, 3);               % anything that is not (near) white
r = find(any(mask, 2));  c = find(any(mask, 1));
if isempty(r) || isempty(c), return; end  % blank page: leave as is
r1 = max(r(1)-pad, 1);   r2 = min(r(end)+pad, size(img,1));
c1 = max(c(1)-pad, 1);   c2 = min(c(end)+pad, size(img,2));
img = img(r1:r2, c1:c2, :);
end


function gs = findGhostscript()
% Find a Ghostscript command: on the PATH first, then the usual Windows install folders.
cands = {'gswin64c', 'gswin32c', 'gs'};
gs = '';
for i = 1:numel(cands)
    [st, ~] = system([cands{i} ' -v']);
    if st == 0, gs = cands{i}; return; end
end
roots = {'C:\Program Files\gs', 'C:\Program Files (x86)\gs'};
for i = 1:numel(roots)
    d = dir(fullfile(roots{i}, 'gs*', 'bin', 'gswin64c.exe'));
    if isempty(d), d = dir(fullfile(roots{i}, 'gs*', 'bin', 'gswin32c.exe')); end
    if ~isempty(d)
        d = d(end);                       % newest version
        gs = ['"' fullfile(d.folder, d.name) '"'];
        return
    end
end
end


%% ========================================================================
%% export_mat_notes (original; the PDF header now lists only the folders that
%% contain that session's files)
%% ========================================================================

function export_mat_notes(folder, includeRawNote)
% EXPORT_MAT_NOTES  Pull the user notes out of every Scanbox .mat file in a
% folder and save them to MatFileInfoNotes_<session>.pdf and
% MatFileInfoNotes_<session>.xlsx (same name, one PDF and one Excel file per session).
%
% Usage:
%   export_mat_notes                       % folder picker, then asks if you want a 2nd folder
%   export_mat_notes('D:\data\111326')     % use one specific folder
%   export_mat_notes({'D:\a', 'D:\b'})     % use two folders (files from both are combined)
%   export_mat_notes(folder, true)         % also print the raw note under each entry
%
% With two folders, the .mat files from both are read together, so a session
% whose files are split between them (e.g. the main folder and its zstacks
% folder) still gets one PDF and one Excel file. The outputs are saved in the
% FIRST folder. The matching .sbx file for the Acq date is looked for in the
% .mat file's own folder first, then in the other folder. If the same acq
% appears in both folders, the copy from the first folder is used.
%
% File names must look like  [date_]session_000_NNN.mat, for example
%   111326_ASW172E3_000_028.mat   ->  session ASW172E3, acq 028
% The session name in the PDF name is taken from the file names, so it always
% matches the files. Files with no "info" variable (e.g. stimulus files such as
% acq2.mat) are skipped and listed in the command window.
%
% Each acquisition is written as:
%   acq NNN
%   * [any comment that came before the coordinates]
%   * x y z coordinates
%   * laser L gpmt G rpmt R
%   * everything else in the note, one idea per bullet
%   * wavelength (always last, if the note has one)
%
% The Excel sheet has one row per acquisition with the columns
%   Acq # | Notes | Test | Stimulus | Location number | Location coordinates |
%   Response | Laser % | Green pmt | Red pmt | Temp | Type | Acq date |
%   Raw note
% Location number and Response are left blank for you to fill in by hand.
% Temp is filled in when the note mentions one. Acq date comes from the date
% modified of the matching .sbx file (blank if none).
% Wavelength has no column of its own; it stays in the Raw note.
% The Stimulus column (one option) is filled from keywords in the note, and that
% stimulus wording is then left out of the Notes column (it stays in the Raw
% note). Test
% follows the Stimulus (Visual stimuli, Spontaneous activity, preKCL zstack,
% postKCl zstack, Zstack), and Type follows the Test (Structural for the
% z-stack tests, Functional for the rest).
% Every cell has text wrapping turned on (needs Windows + Excel; otherwise a
% warning is shown and the sheet is saved unwrapped).
% Acq numbers missing between the first and last file get their own row with
% the note 'no .mat file found in folder' and everything else blank.
%
% Requires MATLAB R2020a or newer (exportgraphics, writecell). No toolboxes needed.
% Typos in the notes are NOT corrected; set includeRawNote = true to compare.

if nargin < 1 || isempty(folder)
    folder = {uigetdir(pwd, 'Select the folder containing the .mat files')};
    if isequal(folder{1}, 0), return; end
    choice = questdlg('Add a second folder?', 'export_mat_notes', 'Yes', 'No', 'No');
    if strcmp(choice, 'Yes')
        f2 = uigetdir(folder{1}, 'Select the second folder');
        if ~isequal(f2, 0), folder{end+1} = f2; end
    end
end
folders = cellstr(folder);
if nargin < 2, includeRawNote = false; end
outFolder = folders{1};                 % PDF and Excel files are saved here

% [date_]session_scan_acq.mat
pat = '^(?:\d{6,7}_)?(.+?)_(\d{3})_(\d{3})\.mat$';

rows = struct('prefix', {}, 'base', {}, 'folder', {}, 'session', {}, ...
              'acqStr', {}, 'acqNum', {}, 'scanNum', {}, 'note', {});
skipped = {};
nFiles = 0;

for fi = 1:numel(folders)
    files = dir(fullfile(folders{fi}, '*.mat'));
    nFiles = nFiles + numel(files);
    for k = 1:numel(files)
        fn    = files(k).name;
        label = fn;
        if numel(folders) > 1, label = fullfile(folders{fi}, fn); end
        tok = regexp(fn, pat, 'tokens', 'once');
        if isempty(tok)
            skipped{end+1} = sprintf('%s (name is not session_000_NNN.mat)', label); %#ok<AGROW>
            continue
        end
        full = fullfile(folders{fi}, fn);
        w = whos('-file', full);
        if ~any(strcmp({w.name}, 'info'))
            skipped{end+1} = sprintf('%s (no "info" variable)', label); %#ok<AGROW>
            continue
        end
        S = load(full, 'info');
        if ~isstruct(S.info) || ~isfield(S.info, 'usernotes')
            skipped{end+1} = sprintf('%s (no usernotes field)', label); %#ok<AGROW>
            continue
        end
        r = struct('prefix',  regexprep(fn, '_\d{3}_\d{3}\.mat$', ''), ...
                   'base',    regexprep(fn, '\.mat$', ''), ...
                   'folder',  folders{fi}, ...
                   'session', tok{1}, ...
                   'acqStr',  tok{3}, ...
                   'acqNum',  str2double(tok{3}), ...
                   'scanNum', str2double(tok{2}), ...
                   'note',    noteToString(S.info.usernotes));
        rows(end+1) = r; %#ok<AGROW>
    end
end

if nFiles == 0
    error('No .mat files found in %s', strjoin(folders, ' or '));
end
if isempty(rows)
    error('No files with user notes were found in %s', strjoin(folders, ' or '));
end

% the same acq in both folders: keep the first copy
keys = arrayfun(@(q) sprintf('%s|%d|%d', q.prefix, q.scanNum, q.acqNum), ...
                rows, 'UniformOutput', false);
[~, keepIdx] = unique(keys, 'stable');
if numel(keepIdx) < numel(rows)
    warning('export_mat_notes:duplicates', ...
            '%d duplicate acq file(s) found in both folders; using the first copy.', ...
            numel(rows) - numel(keepIdx));
    rows = rows(keepIdx);
end

% one PDF and one Excel file per session
prefixes = unique({rows.prefix}, 'stable');
sess = cellfun(@(p) rows(find(strcmp({rows.prefix}, p), 1)).session, ...
               prefixes, 'UniformOutput', false);
useFull = numel(unique(sess)) < numel(sess);   % same session name on two dates

for g = 1:numel(prefixes)
    sel = rows(strcmp({rows.prefix}, prefixes{g}));
    [~, order] = sortrows([[sel.scanNum]' [sel.acqNum]']);
    sel = sel(order);

    name = sess{g};
    if useFull, name = prefixes{g}; end
    name = regexprep(name, '[^\w\-]', '_');
    pdfFile  = fullfile(outFolder, ['MatFileInfoNotes_' name '.pdf']);
    xlsxFile = fullfile(outFolder, ['MatFileInfoNotes_' name '.xlsx']);

    writeNotesPdf(pdfFile, sess{g}, strjoin(unique({sel.folder}, 'stable'), '; '), sel, includeRawNote);
    writeNotesXlsx(xlsxFile, sel, folders);
    fprintf('Wrote %d acquisitions to %s and %s\n', numel(sel), pdfFile, xlsxFile);
end

if ~isempty(skipped)
    fprintf('\nSkipped %d file(s):\n', numel(skipped));
    fprintf('  %s\n', skipped{:});
end
end


%% ------------------------------------------------------------------------
function s = noteToString(u)
% Turn usernotes (char, char matrix, or cell array) into one clean line.
if isempty(u), s = ''; return; end
if iscell(u)
    u = cellfun(@(c) char(c), u(:)', 'UniformOutput', false);
    u = strjoin(u, ' ');
elseif ischar(u) && size(u, 1) > 1
    u = strjoin(cellstr(u)', ' ');
end
s = strtrim(regexprep(char(u), '\s+', ' '));
end


%% ------------------------------------------------------------------------
function p = parseNote(note)
% Break a note into its parts. Fields: pre (comment before the coordinates),
% coords, laser, g (gpmt), r (rpmt), post (everything else), wl (wavelength).
p = struct('pre', {{}}, 'coords', '', 'laser', '', 'g', '', 'r', '', ...
           'post', {{}}, 'wl', '');
if isempty(note), return; end
rest = note;

% 1) wavelength -> goes last
wlExpr = '(?:laser\s+)?wavelength\s*(?:laser\s+)?\d+';
wl = regexp(rest, wlExpr, 'match', 'once', 'ignorecase');
rest = regexprep(rest, wlExpr, ' ', 'once', 'ignorecase');
wl = strtrim(regexprep(wl, '\s+', ' '));

% 2) laser power
laser = '';
t = regexp(rest, 'laser\s*(\d+)', 'tokens', 'once', 'ignorecase');
if ~isempty(t)
    laser = t{1};
    rest = regexprep(rest, 'laser\s*\d+', ' ', 'once', 'ignorecase');
end

% 3) PMT gains
g = ''; r = '';
t = regexp(rest, 'gpmt\s+and\s+rpmt\s+(?:now\s+)?(\d+)', 'tokens', 'once', 'ignorecase');
if ~isempty(t)
    g = t{1}; r = t{1};
    rest = regexprep(rest, 'gpmt\s+and\s+rpmt\s+(?:now\s+)?\d+', ' ', 'once', 'ignorecase');
else
    t = regexp(rest, 'gpmt\s+only\s*(\d+)', 'tokens', 'once', 'ignorecase');
    if ~isempty(t)
        g = t{1};
        rest = regexprep(rest, 'gpmt\s+only\s*\d+', ' ', 'once', 'ignorecase');
    else
        t = regexp(rest, 'gpmt\s*(\d+)', 'tokens', 'once', 'ignorecase');
        if ~isempty(t)
            g = t{1};
            rest = regexprep(rest, 'gpmt\s*\d+', ' ', 'once', 'ignorecase');
        end
        t = regexp(rest, 'r[pm]{1,2}t\s*(\d+)', 'tokens', 'once', 'ignorecase');
        if ~isempty(t)
            r = t{1};
            rest = regexprep(rest, 'r[pm]{1,2}t\s*\d+', ' ', 'once', 'ignorecase');
        end
    end
end

% 4) coordinates = three numbers in a row
coordExpr = '(?<![\w.])-?\d+(?:\.\d+)?\s+-?\d+(?:\.\d+)?\s+-?\d+(?:\.\d+)?(?![\w.])';
[s, e] = regexp(rest, coordExpr, 'start', 'end', 'once');
if isempty(s)
    pre = ''; coords = ''; post = rest;
else
    pre    = rest(1:s-1);
    coords = regexprep(rest(s:e), '\s+', ' ');
    post   = rest(e+1:end);
end

p.pre    = fragments(pre);
p.coords = coords;
p.laser  = laser;
p.g      = g;
p.r      = r;
p.post   = fragments(post);
p.wl     = wl;
end

function bullets = formatNote(note)
% Bullets in the usual order: comment, coordinates, laser/pmt, rest, wavelength.
p = parseNote(note);
parts = {};
if ~isempty(p.laser), parts{end+1} = ['laser ' p.laser]; end
if ~isempty(p.g),     parts{end+1} = ['gpmt ' p.g];      end
if ~isempty(p.r),     parts{end+1} = ['rpmt ' p.r];      end
bullets = [p.pre, nonEmpty(p.coords), nonEmpty(strjoin(parts, ' ')), ...
           p.post, nonEmpty(p.wl)];
end

function c = nonEmpty(s)
if isempty(s), c = {}; else, c = {s}; end
end

function f = fragments(txt)
% One bullet per comma / semicolon / sentence.
f = {};
txt = strtrim(txt);
if isempty(txt), return; end
parts = regexp(txt, '\s*[;,|]\s*|\.\s+(?=[A-Za-z])', 'split');
for i = 1:numel(parts)
    p = regexprep(parts{i}, '^[\s.,;:]+|[\s.,;:\-]+$', '');
    p = regexprep(p, '\s+', ' ');
    if ~isempty(p), f{end+1} = p; end %#ok<AGROW>
end
end


%% ------------------------------------------------------------------------
function writeNotesXlsx(xlsxFile, rows, folders)
% One row per acquisition. Columns follow the Notion table so it can be
% imported there. Test, Stimulus, Location number, Response, Type and Acq date
% are left blank for you to fill in by hand.
hdr = {'Acq #', 'Notes', 'Test', 'Stimulus', 'Location number', ...
       'Location coordinates', 'Response', 'Laser %', 'Green pmt', 'Red pmt', ...
       'Temp', 'Type', 'Acq date', 'Raw note'};
data = cell(0, numel(hdr));
for sc = unique([rows.scanNum])
    sub  = rows([rows.scanNum] == sc);
    have = [sub.acqNum];
    for a = min(have):max(have)          % every acq number between first and last
        idx = find(have == a, 1);
        if isempty(idx)                  % gap: no .mat file for this acq
            row = repmat({''}, 1, numel(hdr));
            row{1} = a;
            row{2} = 'no .mat file found in folder';
        else
            row = buildRow(sub(idx), folders);
        end
        data(end+1, :) = row; %#ok<AGROW>
    end
end
if exist(xlsxFile, 'file'), delete(xlsxFile); end
writecell([hdr; data], xlsxFile);
formatXlsx(xlsxFile);
end

function formatXlsx(xlsxFile)
% Turn on text wrapping in every cell, top-align, and set sensible column
% widths so the rows stay readable. Uses Excel itself (COM), so this needs
% Windows with Excel installed; otherwise the sheet is left unformatted.
[~, info] = fileattrib(xlsxFile);
fullFile = info.Name;
xl = [];
try
    xl = actxserver('Excel.Application');
    xl.DisplayAlerts = false;
    wb = xl.Workbooks.Open(fullFile);
    ws = wb.Sheets.Item(1);
    rng = ws.UsedRange;
    rng.WrapText = true;
    rng.VerticalAlignment = -4160;                    % xlTop
    widths = [7 45 12 14 10 24 12 9 10 9 7 10 12 60]; % one per column
    for c = 1:numel(widths)
        ws.Columns.Item(c).ColumnWidth = widths(c);
    end
    ws.Rows.Item(1).Font.Bold = true;
    rng.Rows.AutoFit;
    wb.Save;
    wb.Close(false);
    xl.Quit;
    delete(xl);
catch err
    warning('export_mat_notes:format', ...
        'Could not turn on text wrapping (%s). The sheet was saved without it.', err.message);
    try, xl.Quit; delete(xl); catch, end %#ok<NOCOM>
end
end

function row = buildRow(r, folders)
% One Excel row for one acquisition (blank cells are filled in by hand).
p = parseNote(r.note);
row = cell(1, 14);
row{1}  = r.acqNum;
stim    = classifyStimulus(r.note);
frags   = [p.pre, p.post];                    % Notes = note minus the stimulus wording
keep    = {};
for i = 1:numel(frags)
    f = stripStimulus(frags{i}, stim);
    if ~isempty(f), keep{end+1} = f; end %#ok<AGROW>
end
row{2}  = strjoin(keep, '; ');
test    = classifyTest(stim, r.note);
row{3}  = test;                               % Test (follows the Stimulus)
row{4}  = stim;                               % Stimulus
row{5}  = '';                                 % Location number (manual)
row{6}  = p.coords;
row{7}  = '';                                 % Response
row{8}  = numOrBlank(p.laser);
row{9}  = numOrBlank(p.g);
row{10} = numOrBlank(p.r);
row{11} = numOrBlank(extractTemp(r.note));
row{12} = testToType(test);                   % Type (follows the Test)
row{13} = sbxDate(folders, r);                 % Acq date
row{14} = r.note;
end

function d = sbxDate(folders, r)
% Acq date from the "date modified" of the matching .sbx file, written as
% "November 13, 2026" (the format Notion reads as a date). The .mat file's own
% folder is searched first, then the other folder. Blank if no .sbx is found.
d = '';
f = [];
search = [{r.folder}, folders(:)'];
for i = 1:numel(search)
    f = dir(fullfile(search{i}, [r.base '.sbx']));
    if ~isempty(f), break; end
end
if isempty(f), return; end
months = {'January','February','March','April','May','June','July', ...
          'August','September','October','November','December'};
v = datevec(f(1).datenum);
d = sprintf('%s %d, %d', months{v(2)}, v(3), v(1));
end

function s = stripStimulus(s, stim)
% Remove the wording that the Stimulus (and Test) column already says, so the
% Notes column only keeps the extra information. The Raw note is not changed.
switch stim
    case 'zstack'
        expr = '(?:(?:pre|post)\s*-?\s*kcl\s*)?z\s*-?\s*stack|(?:pre|post)\s*-?\s*kcl';
    case {'6x4 darkmode', '6x4 dark mode contrast 50%'}
        expr = ['6[xz]4|dark\s*mode|dark|contrast\s*0?\.5|0?\.5\s*contrast|' ...
                'contrast\s*50\s*%?'];
    case '6x4'
        expr = '6[xz]4(?:\s*norm(?:al)?(?:\s*mode)?)?';
    case '8-way gratings'
        expr = '8\s*-?\s*way(?:\s*gratings?)?|gratings?';
    case 'Sparse noise'
        expr = 'sparse\s*-?\s*noise|(?<![A-Za-z0-9])SN1(?![A-Za-z0-9])';
    case 'no stim spont'
        expr = 'no\s*stim\w*|spon\w*(?:\s+for)?';
    case 'abort'
        expr = 'abort';
    case 'big white flashing square for searching'
        expr = 'big\s+white\s+(?:flashing\s+)?square|flash\w*\s+square|white\s+square';
    otherwise
        return
end
s = regexprep(s, expr, ' ', 'ignorecase');
s = regexprep(s, '\s+', ' ');
s = regexprep(s, '^[\s.,;:]+|[\s.,;:\-]+$', '');
end

function t = classifyStimulus(note)
% Fill the Notion "Stimulus" select with ONE option, picking the first rule
% that matches (most specific first). Option names must match Notion exactly.
% Blank when nothing matches.
has = @(expr) ~isempty(regexpi(note, expr, 'once'));
has6x4 = has('6[xz]4');
if has('abort')
    t = 'abort';
elseif has('sparse\s*-?\s*noise|(?<![A-Za-z0-9])SN1(?![A-Za-z0-9])')
    t = 'Sparse noise';
elseif has('8\s*-?\s*way|grating')
    t = '8-way gratings';
elseif has6x4 && has('contrast\s*0?\.5|0?\.5\s*contrast|contrast\s*50|50\s*%')
    t = '6x4 dark mode contrast 50%';
elseif has6x4 && has('dark')
    t = '6x4 darkmode';
elseif has6x4
    t = '6x4';
elseif has('big\s+white|flash\w*\s+square|white\s+square')
    t = 'big white flashing square for searching';
elseif has('no\s*stim|spon')
    t = 'no stim spont';
elseif has('z\s*-?\s*stack')
    t = 'zstack';
else
    t = '';
end
end

function t = classifyTest(stim, note)
% Fill the Notion "Test" from the Stimulus that was chosen:
%   Sparse noise, 6x4 darkmode, 6x4, 8-way gratings, 6x4 dark mode contrast 50%
%                          -> Visual stimuli
%   no stim spont          -> Spontaneous activity
%   zstack                 -> preKCL zstack / postKCl zstack if the note says
%                             pre or post, otherwise Zstack
%   anything else (abort, big white flashing square, blank) -> blank
% The option names must match Notion exactly.
switch stim
    case {'Sparse noise', '6x4 darkmode', '6x4', '8-way gratings', ...
          '6x4 dark mode contrast 50%'}
        t = 'Visual stimuli';
    case 'no stim spont'
        t = 'Spontaneous activity';
    case 'zstack'
        hasPost = ~isempty(regexpi(note, ...
            'post\s*-?\s*kcl|(?<![A-Za-z])post(?![A-Za-z])', 'once'));
        hasPre  = ~isempty(regexpi(note, ...
            'pre\s*-?\s*kcl|(?<![A-Za-z])pre(?![A-Za-z])', 'once'));
        if hasPost
            t = 'postKCl zstack';
        elseif hasPre
            t = 'preKCL zstack';
        else
            t = 'Zstack';
        end
    otherwise
        t = '';
end
end

function t = testToType(test)
% Type is "Structural" for any z-stack Test (Zstack, preKCL zstack, postKCl
% zstack) and "Functional" for every other Test. Blank when Test is blank.
if isempty(test)
    t = '';
elseif ~isempty(regexpi(test, 'zstack', 'once'))
    t = 'Structural';
else
    t = 'Functional';
end
end

function t = extractTemp(note)
% First temperature in the note: a number after the word "temp", otherwise a
% number followed by a capital C (e.g. "15.0 C", "16C"). Blank if none.
t = '';
tok = regexp(note, 'temp\w*\s*(?:is\s+|was\s+|=|:)?\s*(\d+(?:\.\d+)?)', ...
             'tokens', 'once', 'ignorecase');
if isempty(tok)
    tok = regexp(note, '(\d+(?:\.\d+)?)\s*C(?![A-Za-z])', 'tokens', 'once');
end
if ~isempty(tok), t = tok{1}; end
end

function v = numOrBlank(s)
if isempty(s), v = []; else, v = str2double(s); end
end


%% ------------------------------------------------------------------------
function writeNotesPdf(pdfFile, session, folder, rows, includeRaw)
pageW = 8.5; pageH = 11; margin = 0.8;
bulletX = margin + 0.15;      % where the bullet glyph sits
textX   = margin + 0.33;      % where bullet text starts
bodyFS  = 10;
dot     = char(8226);

L = struct('txt', {}, 'fs', {}, 'bold', {}, 'x', {}, 'gap', {}, ...
           'bullet', {}, 'keep', {});

L = addLine(L, ['MatFileInfoNotes - ' session], 16, true, margin, 0, false, false);
fl = wrapText(['Folder: ' folder], 100);
for i = 1:numel(fl)
    L = addLine(L, fl{i}, 9, false, margin, 0.04 * (i == 1), false, false);
end
L = addLine(L, ['Generated: ' datestr(now, 'yyyy-mm-dd HH:MM')], 9, false, margin, 0, false, false);

for k = 1:numel(rows)
    b = formatNote(rows(k).note);
    L = addLine(L, ['acq ' rows(k).acqStr], 11, true, margin, 0.22, false, ~isempty(b));
    for j = 1:numel(b)
        w = wrapText(b{j}, 90);
        for i = 1:numel(w)
            L = addLine(L, w{i}, bodyFS, false, textX, 0.02 * (i == 1), i == 1, false);
        end
    end
    if includeRaw && ~isempty(rows(k).note)
        w = wrapText(['raw: ' rows(k).note], 110);
        for i = 1:numel(w)
            L = addLine(L, w{i}, 8, false, textX, 0.03 * (i == 1), false, false);
        end
    end
end

if exist(pdfFile, 'file'), delete(pdfFile); end

fig = []; ax = []; y = 0; pageIdx = 0;
for i = 1:numel(L)
    h   = L(i).fs / 72 * 1.4;
    gap = L(i).gap;
    extra = 0;
    if L(i).keep, extra = 2 * (bodyFS / 72 * 1.4); end   % keep header with its bullets
    if isempty(fig) || (y - gap - h - extra) < margin
        if ~isempty(fig), finishPage(fig, ax, pdfFile, pageIdx, pageW); end
        pageIdx = pageIdx + 1;
        [fig, ax] = newPage(pageW, pageH);
        y = pageH - margin;
        gap = 0;
    end
    y = y - gap;
    if L(i).bullet
        text(ax, bulletX, y, dot, 'FontName', 'Helvetica', 'FontSize', L(i).fs, ...
             'VerticalAlignment', 'top', 'Interpreter', 'none');
    end
    wt = 'normal'; if L(i).bold, wt = 'bold'; end
    text(ax, L(i).x, y, L(i).txt, 'FontName', 'Helvetica', 'FontSize', L(i).fs, ...
         'FontWeight', wt, 'VerticalAlignment', 'top', 'Interpreter', 'none');
    y = y - h;
end
finishPage(fig, ax, pdfFile, pageIdx, pageW);
end

function L = addLine(L, txt, fs, bold, x, gap, bullet, keep)
L(end+1) = struct('txt', txt, 'fs', fs, 'bold', bold, 'x', x, 'gap', gap, ...
                  'bullet', bullet, 'keep', keep);
end

function [fig, ax] = newPage(w, h)
fig = figure('Visible', 'off', 'Units', 'inches', 'Position', [0 0 w h], ...
             'Color', 'w', 'MenuBar', 'none', 'ToolBar', 'none');
ax = axes('Parent', fig, 'Units', 'normalized', 'Position', [0 0 1 1], ...
          'XLim', [0 w], 'YLim', [0 h], 'Visible', 'off');
end

function finishPage(fig, ax, pdfFile, pageIdx, pageW)
text(ax, pageW / 2, 0.45, sprintf('Page %d', pageIdx), 'FontName', 'Helvetica', ...
     'FontSize', 8, 'HorizontalAlignment', 'center', 'Interpreter', 'none');
try
    exportgraphics(fig, pdfFile, 'Append', pageIdx > 1, ...
                   'ContentType', 'vector', 'Padding', 'figure');
catch
    exportgraphics(fig, pdfFile, 'Append', pageIdx > 1, 'ContentType', 'vector');
end
close(fig);
end

function out = wrapText(s, n)
words = strsplit(s, ' ');
out = {}; cur = '';
for i = 1:numel(words)
    w = words{i};
    if isempty(cur)
        cur = w;
    elseif numel(cur) + 1 + numel(w) <= n
        cur = [cur ' ' w]; %#ok<AGROW>
    else
        out{end+1} = cur; %#ok<AGROW>
        cur = w;
    end
end
if ~isempty(cur), out{end+1} = cur; end
if isempty(out), out = {''}; end
end


%% ========================================================================
%% sbx2stack_multichan (original, unchanged apart from a closing end)
%% ========================================================================

function sbx2stack_multichan(fname)
%%% reads in a z-stack from scanbox and outputs tif stacks for each channel
%%% automatically detects # of z planes and channels
%%% averages multiple sections per plane
%%% example usage sbxstack_multichan('stack_000_test')
%%% outputs a separate grayscale tif stack for each channel
%%% cmn 02-2024

%%% notes from old version
%%% output tif can be opened in FIJI using Import -> BioFormat
%%% for 1-channel image, output is grayscale stack
%%% for 2-channel image, output is an RGB stack (with empty 3rd color -> a result of Matlab imwrite constraints)

clear global
%%% get info from first image
if ~exist([fname '.sbx'],'file')
    sprintf('%s does not exist!',fname)
end
z = sbxread(fname,1,1);

global info;

%%% get some parameters
nch = info.chan.nchan  % number of channels
sched = info.config.knobby.schedule(:,5); % frames where knobby moves to a new plane
nplane = length(sched);  %%% number of planes
nsection = sched(1);  %%% number of sections per plane
sched = [0; sched]; %%% append first plane to start at file 0

for p = 1:nplane
    
    if p/10 == round(p/10)
        sprintf('%d / %d planes done', p, nplane)  %% update status
    end
    
    q = sbxread(fname,sched(p)+1,nsection);  %%% read in all sections at one plane
    mn = median(q,4);   %%% take median average of sections
   
    % old version saved two channels out as a single tif
    %     if nch==2
    %         mn(3,:,:)=0;    %%%  if two-color, need to add 3rd channel (for tif format)
    %         mn = shiftdim(mn,1);  %%% shift color to 3rd dimension
    %     end
    
    %%% save data into tifs!
    for chan = 1:nch
        if(p==1)
            imwrite(squeeze(mn(chan,:,:)),[fname '_' num2str(chan) '.tif'],'tif');
        else
            imwrite(squeeze(mn(chan,:,:)),[fname '_' num2str(chan) '.tif'],'tif','writemode','append');
        end
    end
    
end
end
