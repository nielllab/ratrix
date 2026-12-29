[f p] = uigetfile({'*.sbx'},'sbx file');
fname = fullfile(p,f)
d = sbxread(fname(1:end-4),1,1); %%% read in one frame to determine # of channels
display(sprintf('%d channels',size(d,1)))

spatialBin = input('spatial binning factor: ');
temporalBin = input('temporal binning factor: ');
fullMovie = input('make full movie? (0/1) :');
cycMovie = input('make cycle avg movie? (0/1) :');
chan = input('pmt channel (1/2) : ');
alignData=input('avi align data? 0/1 :');
compress = input('compression? (0/1)');

if cycMovie
    cycLength =input('cycle length (secs) :');
end
movierate = input('framerate :');

[avif avip] = uiputfile({'*.avi'},'output avi file');
avifname = fullfile(avip,avif)

%%% read in sbx data and perform motion correction (if not already done)
display('reading data')
tic

% Claude noted this overrides the user input above, so taking it out
% alignData=0; 
showImages=1;

showImages=1;


[img framerate] = readAlign2p_sbx(fname(1:end-4),alignData,showImages,chan);
if isnan(img)
    display('error reading data')
    return
end

toc
%edit  img = img(:,:,1:round(end/8));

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

d = img(5:5:end,5:5:end,5:5:end);
figure
hist(d(:),100);
lb = 0.5*prctile(d(:),1); ub = 1.5*prctile(d(:),99.9);
sprintf('lower = %0.0f ; upper = %0.0f',lb,ub)
hold on;
plot(lb,0,'g*'); plot(ub,0,'g*');
lb = input('lower limit on range: ');
ub = input('upper limit on range: ');

% Claude replaced this section to cut down on memory usage
% if fullMovie
%     display('converting to movie')
%     cycMov= mat2im(img,gray,[lb ub]);
%     if compress
%         mov = immovie(permute(cycMov,[1 2 4 3]));
%         vid = VideoWriter([avifname(1:end-4) '_small.avi']);
%         %   vid = VideoWriter([avifname(1:end-4) '_fullquality.avi']);
%         %vid.Quality = 100;
%         % for non-compressed
%     else
%         mov = cycMov(:,:,:,1);
%         vid = VideoWriter([avifname(1:end-4) '_noCompress.avi'],'Grayscale AVI');
%     end
%     vid.FrameRate=movierate;
%     
%     open(vid);
%     display('writing movie')
%     writeVideo(vid,mov);
%     close(vid)
% end
if fullMovie
    display('writing movie')
    if compress
        vid = VideoWriter([avifname(1:end-4) '_small.avi']);   % Motion JPEG AVI
        % vid.Quality = 75;   % optional: lower for smaller files
    else
        vid = VideoWriter([avifname(1:end-4) '_noCompress.avi'],'Grayscale AVI');
    end
    vid.FrameRate = movierate;
    open(vid);
    for f = 1:size(img,3)
        frame = mat2gray(img(:,:,f), [lb ub]);   % scales to 0-1, clips outside [lb ub]
        if ~compress
            frame = im2uint8(frame);             % Grayscale AVI expects uint8
        end
        writeVideo(vid, frame);
    end
    close(vid);
end

if cycMovie
    
    global info
    stim = find( info.event_id ==1 | info.event_id==3);
    fr =(info.frame(stim)/binsize); %%% get frame each trigger occured on, and correct for binning
    
    nframes = size(img,3);
    display('doing interp')  %%% interpolate at image frames corresponding to dt interval, making stim framerate = 60Hz
    
    im_dt = (1/framerate)*binsize; %%% 2p sample interval after binning
    dt =0.25;  %%% desired 2p sample interval
    df = dt*60;    %%% desired 2p sample interval in terms of stimulus frames (typical == 15_
    fr = fr(round(df/2):df:end); %%% get 2p frames when desired stimulus intervals occured
    fr=fr(fr<nframes);
    
    tic
    imgInterp = interp1(1:nframes,shiftdim(img,2),fr);
    imgInterp = shiftdim(imgInterp,1);
    toc
    
    frms = cycLength/dt;
    clear cycAvg
    for f = 1:frms
        cycAvg(:,:,f) = mean(imgInterp(:,:,f:frms:end),3);
    end
 
    % Claude replaced this section to reduce memory usage
%     cycMov= mat2im(cycAvg,gray,[lb ub]);
%     mov = immovie(permute(cycMov,[1 2 4 3]));
%     vid = VideoWriter([avifname(1:end-4) '_cycAvgArchive.avi'],'Archival');
%     vid.FrameRate=movierate;
%     open(vid);
%     display('writing movie')
%     writeVideo(vid,mov);
%     close(vid)

vid = VideoWriter([avifname(1:end-4) '_cycAvgArchive.avi'],'Archival');
vid.FrameRate = movierate;
open(vid);
for f = 1:size(cycAvg,3)
    writeVideo(vid, mat2gray(cycAvg(:,:,f), [lb ub]));
end
close(vid);
    
end