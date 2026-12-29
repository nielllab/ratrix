% path to the recording, without extension
fs = dir('*.sbx');
for i = 10:10
    fname = fs(i).name;
    fname = fname(1:end-4)
         % <- edit
   try
         raw = load([fname '.mat'], 'info');
    id  = double(raw.info.event_id(:));
    fr  = double(raw.info.frame(:));
    
    unique(id)'                           % which codes are present
    
    % new format: bit 2 (value 4) = TTL1 rise, bit 3 (value 8) = TTL1 fall
    rise = bitand(id,4) > 0;
    fall = bitand(id,8) > 0;
    ttl1 = find(rise | fall);
    
    rise= rise(ttl1);
    fall = fall(ttl1);
    fr= fr(ttl1);
    
    sum(rise)
    sum(fall)
    
    test = zeros(length(rise),1);
    test(1:2:end) = 1;
%     figure
%     plot(rise-test)
    
    figure
   subplot(2,1,1)
   plot(fr(1:10),rise(1:10))
    xlabel('frame #');
    ylabel('TTL rising 0/1');
    title(sprintf('first 10 TTL signals %s',fname));
    
   subplot(2,1,2)
    plot(diff(fr(rise)))
    xlabel('stim #');
    ylabel('frame difference')
    title('2p frame intervals between TTL rises')
%     
%        subplot(2,1,2)
%     plot(diff(fr(fall)))
%     xlabel('stim #');
%     ylabel('frame difference')
%     title('2p frame intervals between TTL falls')
    
    
   catch
       sprintf('couldnt do %s',fname)
   end
end

