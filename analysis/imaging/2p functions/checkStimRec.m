fname = 'Acq12.mat'
load(fname,'stimRec');

nframes = sum(stimRec.ts~=0);

ts = stimRec.ts(1:nframes);
cond = stimRec.cond(1:nframes);

figure
plot(diff(ts(150:160)))
