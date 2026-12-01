classdef SleepAnalysis < handle
    properties
        gui
        ax1
        ax2
        ax4
        img_show1
        imshow4
        image
        rect_crop
        rect_handle
        filepath_edit
        currentimg
        beginimg
        frameInterval
        frameStride
        intervalLabel
        pixelThreshold
        bodyWidth
        wormSelector
        bodyCorrections = struct('Frame',{},'WormID',{},'Body',{})
        runBodyWidth = NaN
        fitCosts = []
        pointQuality = []
        contrastThreshold
        minArea
        maxStep
        fastbtn
        statusLabel
        dataTable
        refineTargets = []
        sourceKind = ''
        frameTimes = []
        detectionCache = {}
        detectionCacheKeys = {}
        sourceSignature = []
        folderInterval = 10
        videoCacheFolder = ''
        trackingBackground = []
        centerlines = {}
        bodyLengths = []
        activityPct = []
        measuredActivityPct = []
        activitySource = {}
        changedPixels = []
        supportPixels = []
        meanPixelChange = []
        activityStatus = {}
        analyzedTimes = []
        runPixelThreshold = NaN
        frameFiles = {}
        frameNumbers = []
        frameIndex = 1
        candidates = struct('Centroid',{},'Area',{},'Boundary',{},'Centerline',{},'Length',{},'PixelIdxList',{},'Box',{})
        seeds = struct('ID',{},'Centroid',{},'Area',{},'Boundary',{},'Centerline',{},'Length',{})
        positions = [] % frame x xy x worm, native-resolution image pixels
        areas = []
        boundaries = {}
        detectionStatus = {}
        speed_vector = [] % displacement in pixels; activityPct is the primary measurement
        analyzedFrames = []
        overlayHandles = gobjects(0)
        analysisRunning = false
        stopRequested = false
        controls = gobjects(0)
        regionListener
        runInterval = NaN
        runSettings = []
        lastError = ''
    end
    methods
        function obj=SleepAnalysis
            obj.gui=uifigure('Name','Worm Video Activity','Position',[30 50 1400 880]);
            layout=uigridlayout(obj.gui,[2 3]);layout.ColumnWidth={340,'1x','1x'};layout.RowHeight={'1x','1x'};
            panel=uipanel(layout);panel.Layout.Row=[1 2];panel.Layout.Column=1;
            side=uigridlayout(panel,[26 1]);
            side.RowHeight={28,32,28,24,26,26,26,28,28,28,30,30,28,30,26,26,26,26,26,26,52,34,30,28,24,'1x'};
            side.RowSpacing=3;side.Padding=[8 8 8 8];side.Scrollable='on';
            label=uilabel(side,'Text','Worm Video Activity','FontSize',20,'FontWeight','bold');label.Layout.Row=1;
            b=uibutton(side,'Text','Load video (all frames)','ButtonPushedFcn',@obj.videoCallback);b.Layout.Row=2;
            b=uibutton(side,'Text','Load image folder instead','ButtonPushedFcn',@obj.filepath);b.Layout.Row=3;
            obj.filepath_edit=uieditfield(side,'Editable','off');obj.filepath_edit.Layout.Row=4;
            obj.frameStride=sleepNumber(side,5,'Analyze every N frames',1,[1 Inf]);
            obj.frameStride.RoundFractionalValues='on';
            obj.frameStride.Tooltip='1 = every frame; 5 = frames 1, 6, 11, ... from the starting frame. Manual correction frames are also included.';
            [obj.frameInterval,obj.intervalLabel]=sleepNumber(side,6,'Image interval (s)',10,[eps Inf]);
            obj.frameInterval.Tooltip='Time between consecutive image files, before skipping any frames.';
            obj.beginimg=sleepNumber(side,7,'Starting frame',1,[0 Inf]);obj.beginimg.RoundFractionalValues='on';obj.beginimg.ValueChangedFcn=@obj.resetimg;
            browse=uigridlayout(side,[1 3]);browse.Layout.Row=8;browse.Padding=[0 0 0 0];
            uibutton(browse,'Text','<','ButtonPushedFcn',@obj.backbrowse);
            obj.currentimg=uieditfield(browse,'numeric','Value',1,'RoundFractionalValues','on','ValueChangedFcn',@obj.browseFrame);
            uibutton(browse,'Text','>','ButtonPushedFcn',@obj.rightbrowse);
            b=uibutton(side,'Text','Set tracking region (optional)','ButtonPushedFcn',@obj.roi_callback);b.Layout.Row=9;
            b=uibutton(side,'Text','Preview body centerlines','ButtonPushedFcn',@obj.previewCallback);b.Layout.Row=10;
            b=uibutton(side,'Text','Add worm: click its body in preview','ButtonPushedFcn',@obj.addWorm);b.Layout.Row=11;
            b=uibutton(side,'Text','Clear selected worms','ButtonPushedFcn',@obj.clearSeeds);b.Layout.Row=15;
            obj.contrastThreshold=sleepNumber(side,16,'Body contrast threshold',5,[0.1 100]);
            obj.minArea=sleepNumber(side,17,'Minimum body area (px)',480,[1 Inf]);
            obj.maxStep=sleepNumber(side,18,'Max step (px/frame)',40,[1 Inf]);
            obj.pixelThreshold=sleepNumber(side,19,'Pixel-change threshold',10,[1 255]);
            obj.contrastThreshold.ValueChangedFcn=@obj.detectionChanged;obj.minArea.ValueChangedFcn=@obj.detectionChanged;
            label=uilabel(side,'Text','Native-resolution pixels. Choose every Nth frame; video timestamps are preserved. Pixel-change threshold is brightness change (0-255).', ...
                'WordWrap','on','FontSize',11);label.Layout.Row=21;
            obj.fastbtn=uibutton(side,'state','Text','Analyze selected worms','ValueChangedFcn',@obj.fastAna, ...
                'Interruptible','on','BusyAction','queue');obj.fastbtn.Layout.Row=22;
            b=uibutton(side,'Text','Export activity + body points to CSV','ButtonPushedFcn',@obj.exportCallback);b.Layout.Row=23;
            label=uilabel(side,'Text','Cyan points = body centerline; ends are not labeled head/tail.','WordWrap','on','FontSize',11);label.Layout.Row=24;
            label=uilabel(side,'Text','Type a frame number above to review or correct that frame.','FontSize',11);label.Layout.Row=25;
            obj.statusLabel=uilabel(side,'Text','Load a video, check body points, and Add worm for each animal.','WordWrap','on');obj.statusLabel.Layout.Row=26;
            b=uibutton(side,'Text','Trace NEW worm','ButtonPushedFcn',@(~,~) obj.traceBody(0));b.Layout.Row=12;
            obj.bodyWidth=sleepNumber(side,20,'Body region width (px)',24,[2 200]);
            for field=[obj.frameStride obj.frameInterval obj.maxStep obj.pixelThreshold obj.bodyWidth]
                field.ValueChangedFcn=@(~,~) obj.analysisSettingsChanged();
            end
            line=uigridlayout(side,[1 2]);line.Layout.Row=13;line.Padding=[0 0 0 0];line.ColumnWidth={'1x',90};
            uilabel(line,'Text','Worm to correct');obj.wormSelector=uidropdown(line,'Items',{'No worms'},'ItemsData',0,'Value',0);
            b=uibutton(side,'Text','Correct selected worm on THIS frame','ButtonPushedFcn',@(~,~) obj.correctBody());b.Layout.Row=14;
            obj.ax1=uiaxes(layout);obj.ax1.Layout.Row=1;obj.ax1.Layout.Column=2;
            obj.ax4=uiaxes(layout);obj.ax4.Layout.Row=1;obj.ax4.Layout.Column=3;
            obj.ax2=uiaxes(layout);obj.ax2.Layout.Row=2;obj.ax2.Layout.Column=2;
            title(obj.ax1,'Full image');title(obj.ax4,'Body tracking preview');
            obj.ax1.Toolbar.Visible='off';obj.ax4.Toolbar.Visible='off';
            obj.dataTable=uitable(layout);obj.dataTable.Layout.Row=2;obj.dataTable.Layout.Column=3;obj.dataTable.ColumnName={'Time (s)'};obj.dataTable.Data=[];
            xlabel(obj.ax2,'Time from start (s)');ylabel(obj.ax2,'Changed pixels in body region (%)');
            obj.controls=findall(panel,'-property','Enable');
            % Disabling a parent panel also disables Stop, regardless of its Enable.
            obj.controls(obj.controls==obj.fastbtn|obj.controls==panel)=[];
            obj.gui.CloseRequestFcn=@(~,~) delete(obj);
            obj.configureSamplingControls();
        end
        function videoCallback(obj,~,~)
            [file,folder]=uigetfile({'*.mp4;*.avi;*.mov;*.m4v','Video files';'*.*','All files'},'Select worm video');
            if isequal(file,0),return;end
            try
                obj.loadVideo(fullfile(folder,file));
            catch ME
                uialert(obj.gui,ME.message,'Cannot load video');
            end
        end
        function loadVideo(obj,path)
            reader=VideoReader(path);
            [~,name]=fileparts(tempname);cache=fullfile(tempdir,['SleepAnalysis_' name]);mkdir(cache);
            fid=fopen(fullfile(cache,'.sleepanalysis-cache'),'w');fclose(fid);
            cleanup=onCleanup(@() obj.discardUnownedCache(cache));
            progress=uiprogressdlg(obj.gui,'Title','Loading all video frames','Message','Decoding native-resolution frames...','Cancelable','on');
            closeProgress=onCleanup(@() delete(progress));
            files={};times=[];number=0;
            while hasFrame(reader)
                if progress.CancelRequested,return;end
                timestamp=reader.CurrentTime;gray=readFrame(reader);
                if size(gray,3)==3,gray=rgb2gray(gray);end
                number=number+1;files{number}=fullfile(cache,sprintf('frame_%06d.mat',number));
                save(files{number},'gray','-v6');times(number)=timestamp;
                if mod(number,10)==0
                    progress.Value=min(1,reader.CurrentTime/reader.Duration);
                    progress.Message=sprintf('%d frames decoded, %.1f / %.1f seconds',number,reader.CurrentTime,reader.Duration);drawnow;
                end
            end
            if number==0,error('SleepAnalysis:EmptyVideo','No readable frames in this video.');end
            if any(diff(times)<=0),error('SleepAnalysis:Timestamps','Video timestamps are not strictly increasing.');end
            if strcmp(obj.sourceKind,'images'),obj.folderInterval=obj.frameInterval.Value;end
            obj.resetSource();obj.videoCacheFolder=cache;obj.sourceKind='video';
            obj.frameFiles=files;obj.frameNumbers=1:number;obj.frameTimes=times;
            obj.filepath_edit.Value=path;obj.beginimg.Value=1;
            if number>1,obj.frameInterval.Value=median(diff(times));else,obj.frameInterval.Value=1/reader.FrameRate;end
            obj.configureSamplingControls();
            obj.readFrame(1);obj.refreshPreview();
            obj.statusLabel.Text=sprintf('%d video frames loaded. Set Analyze every N frames, add worms, then Analyze.',number);
        end
        function discardUnownedCache(obj,folder)
            if ~strcmp(obj.videoCacheFolder,folder),sleepRemoveCache(folder);end
        end
        function resetSource(obj)
            obj.clearAnalysis();obj.seeds=struct('ID',{},'Centroid',{},'Area',{},'Boundary',{},'Centerline',{},'Length',{});
            obj.frameStride.Value=1;
            if obj.roiExists(obj.rect_handle),delete(obj.rect_handle);end
            obj.rect_handle=[];obj.image=[];obj.candidates=[];
            obj.detectionCache={};obj.detectionCacheKeys={};
            obj.trackingBackground=[];
            sleepRemoveCache(obj.videoCacheFolder);obj.videoCacheFolder='';obj.bodyCorrections=struct('Frame',{},'WormID',{},'Body',{});obj.updateWormSelector();
        end
        function filepath(obj,~,~)
            folder=uigetdir(pwd,'Select Sleep Frames Folder');
            if isequal(folder,0), return; end
            try
                obj.loadFrames(folder);
            catch ME
                uialert(obj.gui,ME.message,'Cannot load frames');
            end
        end
        function loadFrames(obj,folder)
            files=dir(fullfile(folder,'*.jpg'));tokens=regexp({files.name},'^worm(\d+)\.jpg$','tokens','once');
            keep=~cellfun('isempty',tokens);files=files(keep);tokens=tokens(keep);
            if isempty(files),error('SleepAnalysis:NoFrames','No worm<number>.jpg images found.');end
            numbers=cellfun(@(x) str2double(x{1}),tokens);[numbers,order]=sort(numbers);
            if any(diff(numbers)~=1),error('SleepAnalysis:MissingFrames','Restore missing numbered images before analysis.');end
            if strcmp(obj.sourceKind,'images'),obj.folderInterval=obj.frameInterval.Value;end
            obj.resetSource();obj.frameInterval.Value=obj.folderInterval;obj.sourceKind='images';obj.frameFiles=cellfun(@(x) fullfile(folder,x),{files(order).name},'UniformOutput',false);
            obj.frameNumbers=numbers;obj.frameTimes=(0:numel(numbers)-1)*obj.frameInterval.Value;
            obj.filepath_edit.Value=folder;obj.beginimg.Value=numbers(1);obj.configureSamplingControls();
            obj.readFrame(1);obj.refreshPreview();
            obj.statusLabel.Text=sprintf('%d images loaded. Set Analyze every N frames and the time between images, then select worms.',numel(numbers));
        end
        function configureSamplingControls(obj)
            % Only image folders need user-supplied timing. Video timing comes
            % from the file; the integer frame step controls sampling for both.
            line=obj.frameInterval.Parent;grid=line.Parent;row=line.Layout.Row;
            if strcmp(obj.sourceKind,'images')
                obj.frameInterval.Editable='on';line.Visible='on';grid.RowHeight{row}=26;
            else
                obj.frameInterval.Editable='off';line.Visible='off';grid.RowHeight{row}=0;
            end
        end
        function readFrame(obj,index,render,detect)
            if nargin<3,render=true;end
            if index<1||index>numel(obj.frameFiles),error('SleepAnalysis:FrameRange','No image at this frame.');end
            if nargin<4,detect=~any(obj.analyzedFrames==obj.frameNumbers(index));end
            img=obj.frameImage(index);
            info=dir(obj.frameFiles{index});obj.sourceSignature=[info.bytes info.datenum];
            obj.image=img;obj.frameIndex=index;
            if render
            obj.currentimg.Value=obj.frameNumbers(index);
            if isgraphics(obj.img_show1),obj.img_show1.CData=img;
            else,obj.img_show1=imshow(img,'Parent',obj.ax1);end
            obj.ax1.XLim=[0.5 size(img,2)+0.5];obj.ax1.YLim=[0.5 size(img,1)+0.5];
            title(obj.ax1,sprintf('Frame %d (%.3f s)',obj.currentimg.Value,obj.frameTimes(index)));
            end
            obj.mask_img(render,detect);
        end
        function img=frameImage(obj,index)
            if strcmp(obj.sourceKind,'video')
                data=load(obj.frameFiles{index},'gray');img=data.gray;
            else
                img=imread(obj.frameFiles{index});if size(img,3)==3,img=rgb2gray(img);end
            end
        end
        function prepareBackground(obj)
            if ~isempty(obj.trackingBackground),return;end
            % Bound sample-stack memory for large native-resolution recordings.
            count=min([31 numel(obj.frameFiles) max(3,floor(64e6/numel(obj.image)))]);
            indices=unique(round(linspace(1,numel(obj.frameFiles),count)));
            samples=zeros([size(obj.image) numel(indices)],'like',obj.image);
            for k=1:numel(indices)
                if obj.checkStop(),error('SleepAnalysis:Cancelled','Analysis cancelled.');end
                obj.statusLabel.Text=sprintf('Estimating stationary background: %d / %d samples.',k,numel(indices));
                samples(:,:,k)=obj.frameImage(indices(k));
            end
            obj.trackingBackground=median(samples,3);
        end
        function mask_img(obj,render,detect)
            if nargin<2,render=true;end
            if nargin<3,detect=true;end
            if isempty(obj.image),error('SleepAnalysis:NoFrames','Load frames first.');end
            [height,width]=size(obj.image);
            bounds=[1 1 width height];
            if obj.roiExists(obj.rect_handle)
                r=obj.rect_handle.Position;
                bounds=[max(1,ceil(r(1))) max(1,ceil(r(2))) min(width,floor(r(1)+r(3))) min(height,floor(r(2)+r(4)))];
            end
            if bounds(3)-bounds(1)<2 || bounds(4)-bounds(2)<2
                error('SleepAnalysis:ROI','Tracking region must lie inside the image.');
            end
            obj.rect_crop=obj.image(bounds(2):bounds(4),bounds(1):bounds(3));
            if render
            if isgraphics(obj.imshow4),obj.imshow4.CData=obj.rect_crop;
            else,obj.imshow4=imshow(obj.rect_crop,'Parent',obj.ax4);end
            obj.imshow4.XData=bounds([1 3]);obj.imshow4.YData=bounds([2 4]);
            obj.ax4.XLim=bounds([1 3])+[-0.5 0.5];obj.ax4.YLim=bounds([2 4])+[-0.5 0.5];
            end
            if ~detect,obj.candidates=[];return;end
            baseKey=[bounds obj.contrastThreshold.Value obj.minArea.Value obj.sourceSignature];
            key=[baseKey reshape(obj.refineTargets',1,[])];
            if numel(obj.detectionCacheKeys)>=obj.frameIndex&&(isequal(obj.detectionCacheKeys{obj.frameIndex},key)||isequal(obj.detectionCacheKeys{obj.frameIndex},baseKey))
                obj.candidates=obj.detectionCache{obj.frameIndex};return;
            end
            offset=bounds(1:2)-1;targets=obj.refineTargets;
            if ~isempty(targets),targets(:,1:2)=targets(:,1:2)-offset;end
            detected=sleepDetectWorms(obj.rect_crop,obj.contrastThreshold.Value,obj.minArea.Value,targets);
            for k=1:numel(detected)
                detected(k).Centroid=detected(k).Centroid+offset;
                detected(k).Boundary=detected(k).Boundary+offset;
                detected(k).Centerline=detected(k).Centerline+offset;
                detected(k).Box=detected(k).Box+[offset offset];
                [rr,cc]=ind2sub(size(obj.rect_crop),detected(k).PixelIdxList);
                detected(k).PixelIdxList=sub2ind(size(obj.image),rr+offset(2),cc+offset(1));
            end
            obj.candidates=detected;obj.detectionCache{obj.frameIndex}=detected;obj.detectionCacheKeys{obj.frameIndex}=key;
        end
        function tf=roiExists(~,roi)
            tf=~isempty(roi)&&isobject(roi)&&isvalid(roi);
        end
        function roi_callback(obj,~,~)
            if isempty(obj.image),uialert(obj.gui,'Load images first.','No frames');return;end
            obj.clearSeeds();
            if obj.roiExists(obj.rect_handle),delete(obj.rect_handle);end
            obj.rect_handle=drawrectangle(obj.ax1,'Position',[1 1 size(obj.image,2)-1 size(obj.image,1)-1], ...
                'Color','yellow','Label','Tracking region');
            obj.regionListener=addlistener(obj.rect_handle,'ROIMoved',@obj.detectionChanged);
            obj.statusLabel.Text='Resize the yellow region to cover all target paths, then Preview outlines.';
        end
        function previewCallback(obj,~,~)
            try
                obj.mask_img();obj.refreshPreview();
                obj.statusLabel.Text='Check that body points follow the entire worm. Adjust body contrast if needed, then Add worm.';
            catch ME
                uialert(obj.gui,ME.message,'Preview');
            end
        end
        function refreshPreview(obj)
            obj.clearOverlays();
            for k=1:numel(obj.candidates)
                obj.drawOutline(obj.candidates(k).Boundary,[],[0.55 0.55 0.55],'',false,obj.candidates(k).Centerline);
            end
            index=find(obj.analyzedFrames==obj.currentimg.Value,1);
            for w=1:numel(obj.seeds)
                correction=find([obj.bodyCorrections.Frame]==obj.currentimg.Value & [obj.bodyCorrections.WormID]==w,1);
                if ~isempty(correction)
                    body=obj.bodyCorrections(correction).Body;
                    pixels=sleepBodyRegion(body,size(obj.image),obj.bodyWidth.Value/2);mask=false(size(obj.image));mask(pixels)=true;b=bwboundaries(mask,'noholes');
                    obj.drawOutline(b{1}(:,[2 1]),mean(body,1),obj.trackColor(w),sprintf('W%d manual',w),true,body);
                elseif ~isempty(index)&&all(isfinite(obj.positions(index,:,w)))
                    obj.drawOutline(obj.boundaries{index,w},obj.positions(index,:,w),obj.trackColor(w),sprintf('W%d',w),true,obj.centerlines{index,w});
                elseif obj.currentimg.Value==obj.beginimg.Value
                    obj.drawOutline(obj.seeds(w).Boundary,obj.seeds(w).Centroid,obj.trackColor(w),sprintf('W%d',w),true,obj.seeds(w).Centerline);
                end
            end
        end
        function updateWormSelector(obj)
            if isempty(obj.seeds)
                obj.wormSelector.Items={'No worms'};obj.wormSelector.ItemsData=0;obj.wormSelector.Value=0;
            else
                old=obj.wormSelector.Value;obj.wormSelector.Items=arrayfun(@(w) sprintf('W%d',w),1:numel(obj.seeds),'UniformOutput',false);
                obj.wormSelector.ItemsData=1:numel(obj.seeds);obj.wormSelector.Value=max(1,min(numel(obj.seeds),old));
            end
        end
        function browseFrame(obj,~,~)
            index=find(obj.frameNumbers==obj.currentimg.Value,1);
            if isempty(index)
                if ~isempty(obj.frameNumbers),obj.currentimg.Value=obj.frameNumbers(obj.frameIndex);end
                uialert(obj.gui,'Enter a loaded frame number.','Frame');return;
            end
            obj.readFrame(index);obj.refreshPreview();
        end
        function addWorm(obj,~,~)
            if isempty(obj.frameFiles),uialert(obj.gui,'Load images first.','No frames');return;end
            first=find(obj.frameNumbers==obj.beginimg.Value,1);obj.readFrame(first,true,true);obj.refreshPreview();
            obj.statusLabel.Text='Click the body of one worm in the right preview.';
            marker=drawpoint(obj.ax4,'Color','yellow');
            if ~obj.roiExists(marker),return;end
            point=marker.Position;delete(marker);
            try
                obj.addWormAt(point);
            catch ME
                uialert(obj.gui,ME.message,'Select worm');
            end
        end
        function addWormAt(obj,point)
            if obj.currentimg.Value~=obj.beginimg.Value,error('SleepAnalysis:SeedFrame','Select worms on the starting frame.');end
            if isempty(obj.candidates),error('SleepAnalysis:Detection','No outlines found. Lower the contrast threshold or minimum area.');end
            distance=Inf(1,numel(obj.candidates));
            for k=1:numel(obj.candidates)
                b=obj.candidates(k).Boundary;
                if inpolygon(point(1),point(2),b(:,1),b(:,2)),distance(k)=0;
                else,distance(k)=min(hypot(b(:,1)-point(1),b(:,2)-point(2)));end
            end
            [best,k]=min(distance);
            if best>24,error('SleepAnalysis:Detection','No outline near that click. Adjust the threshold until the outline covers the body.');end
            candidate=obj.candidates(k);
            branched=isfield(candidate,'Ambiguous')&&candidate.Ambiguous;
            if isempty(candidate.Centerline)
                error('SleepAnalysis:BodyModel','This object has no clear body centerline. Use Trace NEW worm to mark its visible path, or choose a clearer starting frame.');
            end
            for w=1:numel(obj.seeds)
                if norm(obj.seeds(w).Centroid-candidate.Centroid)<1
                    error('SleepAnalysis:Duplicate','That worm is already selected.');
                end
            end
            obj.clearAnalysis();
            obj.seeds(end+1)=struct('ID',numel(obj.seeds)+1,'Centroid',candidate.Centroid, ...
                'Area',candidate.Area,'Boundary',candidate.Boundary,'Centerline',candidate.Centerline, ...
                'Length',sum(vecnorm(diff(candidate.Centerline),2,2)));
            obj.updateWormSelector();obj.wormSelector.Value=numel(obj.seeds);obj.refreshPreview();
            obj.statusLabel.Text=sprintf('%d worm(s) selected. Add another or Analyze selected worms.',numel(obj.seeds));
            if branched,obj.statusLabel.Text=sprintf('W%d has a branched outline. Check that its cyan points follow ONE worm; use Correct selected worm if needed.',numel(obj.seeds));end
        end
        function correctBody(obj)
            if isempty(obj.seeds)||obj.wormSelector.Value==0,uialert(obj.gui,'Add a worm first, then choose its ID.','No selected worm');return;end
            obj.traceBody(obj.wormSelector.Value);
        end
        function traceBody(obj,id)
            if isempty(obj.frameFiles),uialert(obj.gui,'Load a video or image folder first.','No frames');return;end
            if id==0
                if ~isempty(obj.seeds)&&obj.wormSelector.Value==0,uialert(obj.gui,'Select a worm ID to correct.','Body trace');return;end
                first=find(obj.frameNumbers==obj.beginimg.Value,1);obj.readFrame(first,true,true);obj.refreshPreview();
                obj.statusLabel.Text='NEW worm: click along its middle from tip to tip; double-click to finish.';
            else
                obj.statusLabel.Text=sprintf('Correct W%d on frame %d: click along its middle from tip to tip; double-click to finish.',id,obj.currentimg.Value);
            end
            line=drawpolyline(obj.ax4,'Color','cyan');
            if ~obj.roiExists(line),return;end
            points=line.Position;delete(line);
            try,obj.addBodyTrace(points,id);catch ME,uialert(obj.gui,ME.message,'Body trace');end
        end
        function addBodyTrace(obj,points,id)
            % Explicit ID: zero always adds; a positive ID always corrects it.
            if nargin<3,id=0;end
            if id<0||id>numel(obj.seeds)||id~=round(id),error('SleepAnalysis:WormID','Choose an existing worm to correct.');end
            if id==0&&obj.currentimg.Value~=obj.beginimg.Value,error('SleepAnalysis:SeedFrame','Add new worms on the starting frame.');end
            if obj.currentimg.Value<obj.beginimg.Value,error('SleepAnalysis:CorrectionFrame','Correct a frame at or after the starting frame.');end
            body=obj.bodyFromTrace(points);
            if id==0,id=numel(obj.seeds)+1;end
            if id<=numel(obj.seeds)
                old=obj.seeds(id).Centerline;
                if mean(vecnorm(body-old,2,2))>mean(vecnorm(flipud(body)-old,2,2)),body=flipud(body);end
            end
            if obj.currentimg.Value==obj.beginimg.Value
                obj.clearAnalysis();
                pixels=sleepBodyRegion(body,size(obj.image),obj.bodyWidth.Value/2);
                mask=false(size(obj.image));mask(pixels)=true;b=bwboundaries(mask,'noholes');
                obj.seeds(id)=struct('ID',id,'Centroid',mean(body,1),'Area',numel(pixels), ...
                    'Boundary',b{1}(:,[2 1]),'Centerline',body,'Length',sum(vecnorm(diff(body),2,2)));
            else
                % A correction invalidates this frame and later frames, not the
                % completed prefix. All worms are recomputed across this boundary
                % because their measurement bands and ID assignments interact.
                obj.truncateAnalysisBefore(obj.currentimg.Value);
            end
            correction=find([obj.bodyCorrections.Frame]==obj.currentimg.Value & [obj.bodyCorrections.WormID]==id,1);
            if isempty(correction),correction=numel(obj.bodyCorrections)+1;end
            obj.bodyCorrections(correction)=struct('Frame',obj.currentimg.Value,'WormID',id,'Body',body);
            obj.updateWormSelector();obj.wormSelector.Value=id;obj.refreshPreview();
            obj.updateAnalysisButton();
            obj.statusLabel.Text=sprintf('W%d trace saved on frame %d. %d earlier frames retained. Click %s to proceed.', ...
                id,obj.currentimg.Value,numel(obj.analyzedFrames),obj.fastbtn.Text);
        end
        function body=bodyFromTrace(obj,points)
            if size(points,1)<2||size(points,2)~=2||any(~isfinite(points(:)))
                error('SleepAnalysis:Trace','Trace at least two different body points.');
            end
            if any(points(:,1)<1|points(:,1)>size(obj.image,2)|points(:,2)<1|points(:,2)>size(obj.image,1))
                error('SleepAnalysis:Trace','Keep the trace inside the image.');
            end
            if obj.roiExists(obj.rect_handle)
                r=obj.rect_handle.Position;
                if any(points(:,1)<r(1)|points(:,1)>r(1)+r(3)|points(:,2)<r(2)|points(:,2)>r(2)+r(4))
                    error('SleepAnalysis:TraceROI','Keep the trace inside the tracking region, or enlarge that region first.');
                end
            end
            arc=[0;cumsum(vecnorm(diff(points),2,2))];[arc,keep]=unique(arc,'stable');
            if arc(end)<10,error('SleepAnalysis:Trace','The body trace is too short.');end
            body=interp1(arc,points(keep,:),linspace(0,arc(end),21),'linear');
        end
        function detectionChanged(obj,~,~)
            obj.clearSeeds();
            if ~isempty(obj.frameFiles)
                first=find(obj.frameNumbers==obj.beginimg.Value,1);
                obj.readFrame(first);obj.refreshPreview();
                obj.statusLabel.Text='Detection settings changed. Check outlines and select worms again.';
            end
        end
        function clearSeeds(obj,varargin)
            obj.clearAnalysis();
            obj.seeds=struct('ID',{},'Centroid',{},'Area',{},'Boundary',{},'Centerline',{},'Length',{});
            obj.bodyCorrections=struct('Frame',{},'WormID',{},'Body',{});obj.updateWormSelector();
            obj.statusLabel.Text='Selections cleared. Preview outlines and Add worm.';
            if ~isempty(obj.image),obj.refreshPreview();end
        end
        function clearAnalysis(obj)
            obj.runSettings=[];
            obj.fitCosts=[];obj.pointQuality=[];obj.positions=[];obj.areas=[];obj.boundaries={};obj.detectionStatus={};
            obj.speed_vector=[];obj.analyzedFrames=[];obj.analyzedTimes=[];obj.centerlines={};obj.bodyLengths=[];
            obj.activityPct=[];obj.measuredActivityPct=[];obj.activitySource={};obj.changedPixels=[];obj.supportPixels=[];obj.meanPixelChange=[];obj.activityStatus={};obj.clearOverlays();
            cla(obj.ax2);legend(obj.ax2,'off');obj.dataTable.Data=[];
            obj.dataTable.ColumnName={'Time (s)'};
            xlabel(obj.ax2,'Time from starting frame (s)');ylabel(obj.ax2,'Changed pixels in body region (%)');
            if ~obj.analysisRunning,obj.updateAnalysisButton();end
        end
        function truncateAnalysisBefore(obj,frame)
            count=sum(obj.analyzedFrames<frame);
            if count==0,obj.clearAnalysis();return;end
            obj.analyzedFrames=obj.analyzedFrames(1:count);obj.analyzedTimes=obj.analyzedTimes(1:count);
            obj.positions=obj.positions(1:count,:,:);
            fields={'fitCosts','pointQuality','areas','boundaries','detectionStatus', ...
                'centerlines','bodyLengths','activityPct','measuredActivityPct','activitySource','changedPixels','supportPixels', ...
                'meanPixelChange','activityStatus'};
            for k=1:numel(fields)
                values=obj.(fields{k});obj.(fields{k})=values(1:count,:);
            end
            obj.speed_vector=obj.speed_vector(1:count-1,:);
            obj.clearOverlays();obj.updatePlot();
        end
        function settings=analysisSettings(obj)
            settings=[obj.beginimg.Value obj.frameStride.Value obj.frameInterval.Value obj.pixelThreshold.Value ...
                obj.bodyWidth.Value obj.maxStep.Value obj.contrastThreshold.Value obj.minArea.Value];
            if obj.roiExists(obj.rect_handle),settings=[settings obj.rect_handle.Position];end
        end
        function next=continuationIndex(obj)
            next=[];
            if isempty(obj.analyzedFrames)||~isequal(obj.runSettings,obj.analysisSettings()),return;end
            indices=obj.analysisIndices();count=numel(obj.analyzedFrames);
            if count>=numel(indices),return;end
            if isequal(obj.analyzedFrames,obj.frameNumbers(indices(1:count))),next=indices(count+1);end
        end
        function indices=analysisIndices(obj)
            first=find(obj.frameNumbers==obj.beginimg.Value,1);
            if isempty(first),indices=[];return;end
            indices=sleepSampleFrames(numel(obj.frameFiles),first,obj.frameStride.Value);
            % An explicit correction is always analyzed, even between the
            % regular samples. The regular sampling grid stays fixed.
            anchors=find(ismember(obj.frameNumbers,[obj.bodyCorrections.Frame])&obj.frameNumbers>=obj.beginimg.Value);
            indices=unique([indices anchors]);
        end
        function updateAnalysisButton(obj)
            if obj.analysisRunning,return;end
            next=obj.continuationIndex();
            if isempty(next),obj.fastbtn.Text='Analyze selected worms';
            else,obj.fastbtn.Text=sprintf('Continue from frame %d',obj.frameNumbers(next));end
        end
        function analysisSettingsChanged(obj)
            if strcmp(obj.sourceKind,'images')
                obj.folderInterval=obj.frameInterval.Value;
                obj.frameTimes=(0:numel(obj.frameFiles)-1)*obj.frameInterval.Value;
            end
            obj.updateAnalysisButton();
            if ~isempty(obj.analyzedFrames)&&~isequal(obj.runSettings,obj.analysisSettings())
                obj.statusLabel.Text='Analysis settings changed. Analyze will rerun from the starting frame to keep measurements consistent.';
            end
        end
        function [models,bodies,reference,lastSeen,previousImage,previousPixels]=restoreTrackingState(obj,first,next)
            worms=numel(obj.seeds);models=obj.seeds;bodies={obj.seeds.Centerline};
            reference=cell(1,worms);lastSeen=repmat(first,1,worms);
            previousImage=[];previousPixels=cell(1,worms);initialImage=obj.frameImage(first);
            if next>first
                prior=find(obj.frameNumbers==obj.analyzedFrames(end),1);
                previousImage=obj.frameImage(prior);
            end
            for w=1:worms
                anchor=bodies{w};anchorImage=initialImage;historyFrame=obj.frameNumbers(first);
                if next>first
                    corrections=find([obj.bodyCorrections.WormID]==w & [obj.bodyCorrections.Frame]<obj.frameNumbers(next));
                    if ~isempty(corrections)
                        [~,latest]=max([obj.bodyCorrections(corrections).Frame]);correction=obj.bodyCorrections(corrections(latest));
                        anchor=correction.Body;historyFrame=correction.Frame;
                        anchorImage=obj.frameImage(find(obj.frameNumbers==historyFrame,1));
                    end
                end
                models(w).Length=sum(vecnorm(diff(anchor),2,2));
                models(w).LengthEstimate=models(w).Length;
                models(w).Background=sleepSelectBackground(anchorImage,anchor,obj.trackingBackground,obj.contrastThreshold.Value);
                models(w).Velocity=[0 0];models(w).HistoryFrame=historyFrame;
                if next==first,continue;end
                seen=find(isfinite(obj.positions(:,1,w)));
                if isempty(seen),reference{w}=initialImage;
                else
                    row=seen(end);bodies{w}=obj.centerlines{row,w};
                    models(w).Length=sum(vecnorm(diff(bodies{w}),2,2));
                    lastSeen(w)=find(obj.frameNumbers==obj.analyzedFrames(row),1);
                    reference{w}=obj.frameImage(lastSeen(w));
                end
                seen=seen(obj.analyzedFrames(seen)>=historyFrame);
                for observed=obj.bodyLengths(seen,w)'
                    models(w).LengthEstimate=0.8*models(w).LengthEstimate+0.2*observed;
                end
                models(w).ReferenceAppearance=sleepTrackingImage(reference{w},models(w).Background);
                if numel(seen)>=6
                    past=seen(end-5);pastFrame=find(obj.frameNumbers==obj.analyzedFrames(past),1);
                    models(w).Velocity=(mean(bodies{w},1)-obj.positions(past,:,w))/(lastSeen(w)-pastFrame);
                end
                body=obj.centerlines{end,w};
                if ~isempty(body),previousPixels{w}=sleepBodyRegion(body,size(previousImage),obj.runBodyWidth/2);end
            end
        end
        function clearOverlays(obj)
            delete(obj.overlayHandles(isgraphics(obj.overlayHandles)));obj.overlayHandles=gobjects(0);
        end
        function color=trackColor(~,id)
            colors=lines(max(7,id));color=colors(id,:);
        end
        function drawOutline(obj,boundary,center,color,label,bothAxes,body)
            axesList=obj.ax4;
            if bothAxes,axesList=[obj.ax4 obj.ax1];end
            for ax=axesList
                hold(ax,'on');
                % Separate edges avoid long sharp-join spikes in UIAxes rendering.
                x=[boundary(1:end-1,1) boundary(2:end,1) NaN(size(boundary,1)-1,1)]';
                y=[boundary(1:end-1,2) boundary(2:end,2) NaN(size(boundary,1)-1,1)]';
                h=plot(ax,x(:),y(:),'-','Color',color,'LineWidth',1.4);
                obj.overlayHandles(end+1)=h;
                if ~isempty(body)
                    lineColor=[0 0.85 0.9];if isempty(center),lineColor=[0.65 0.65 0.65];end
                    bx=[body(1:end-1,1) body(2:end,1) NaN(size(body,1)-1,1)]';
                    by=[body(1:end-1,2) body(2:end,2) NaN(size(body,1)-1,1)]';
                    h=plot(ax,bx(:),by(:),'-','Color',lineColor,'LineWidth',1);obj.overlayHandles(end+1)=h;
                    h=plot(ax,body(:,1),body(:,2),'.','Color',lineColor,'MarkerSize',7);obj.overlayHandles(end+1)=h;
                end
                if ~isempty(center)
                    h=plot(ax,center(1),center(2),'+','Color',color,'MarkerSize',9,'LineWidth',1.8);obj.overlayHandles(end+1)=h;
                    h=text(ax,center(1)+5,center(2),label,'Color',color,'FontWeight','bold');obj.overlayHandles(end+1)=h;
                end
            end
        end
        function resetimg(obj,~,~)
            index=find(obj.frameNumbers==obj.beginimg.Value,1);
            if isempty(index)
                if ~isempty(obj.frameNumbers),obj.beginimg.Value=obj.frameNumbers(1);end
                uialert(obj.gui,'Choose a loaded starting frame.','Start frame');return;
            end
            obj.clearSeeds();obj.readFrame(index);obj.refreshPreview();
        end
        function rightbrowse(obj,~,~)
            if obj.frameIndex<numel(obj.frameFiles),obj.readFrame(obj.frameIndex+1);obj.refreshPreview();end
        end
        function backbrowse(obj,~,~)
            if obj.frameIndex>1,obj.readFrame(obj.frameIndex-1);obj.refreshPreview();end
        end
        function fastAna(obj,~,~)
            if obj.analysisRunning
                if ~obj.fastbtn.Value,obj.requestStop();end
                return;
            end
            if ~obj.fastbtn.Value,return;end
            obj.analysisRunning=true;obj.stopRequested=false;obj.lastError='';cleanup=onCleanup(@() obj.finishAnalysis());
            try
                if isempty(obj.seeds),error('SleepAnalysis:Seeds','Add or trace each worm before analyzing.');end
                if any(~isfinite([obj.frameStride.Value obj.frameInterval.Value obj.maxStep.Value obj.pixelThreshold.Value obj.bodyWidth.Value]))
                    error('SleepAnalysis:Settings','Analysis settings must be finite positive numbers.');
                end
                first=find(obj.frameNumbers==obj.beginimg.Value,1);
                if isempty(first),error('SleepAnalysis:Start','Choose a loaded starting frame.');end
                if strcmp(obj.sourceKind,'images'),obj.frameTimes=(0:numel(obj.frameFiles)-1)*obj.frameInterval.Value;end
                indices=obj.analysisIndices();
                next=obj.continuationIndex();
                if isempty(next),obj.clearAnalysis();next=first;end
                obj.fastbtn.Text='Stop';set(obj.controls(isgraphics(obj.controls)),'Enable','off');
                if obj.roiExists(obj.rect_handle),obj.rect_handle.InteractionsAllowed='none';end
                obj.runInterval=obj.frameInterval.Value;obj.runPixelThreshold=obj.pixelThreshold.Value;obj.runBodyWidth=obj.bodyWidth.Value;
                obj.runSettings=obj.analysisSettings();
                obj.prepareBackground();
                backgroundContrast=sleepTrackingImage(obj.trackingBackground);
                worms=numel(obj.seeds);
                [models,bodies,reference,lastSeen,previousImage,previousPixels]=obj.restoreTrackingState(first,next);
                for f=indices(indices>=next)
                    if obj.checkStop(),break;end
                    % Show each selected frame without carrying the preceding
                    % frame's outlines onto its image while fitting is in progress.
                    obj.clearOverlays();obj.readFrame(f,true,false);
                    obj.statusLabel.Text=sprintf('Analyzing frame %d (%d of %d selected)...',obj.frameNumbers(f),numel(obj.analyzedFrames)+1,numel(indices));
                    proposed=cell(1,worms);currentPixels=cell(1,worms);
                    [foregroundAppearance,rawAppearance]=sleepTrackingImage(obj.image,[],backgroundContrast);
                    sampleStep=1;
                    if ~isempty(obj.analyzedFrames)
                        prior=find(obj.frameNumbers==obj.analyzedFrames(end),1);
                        sampleStep=f-prior;
                    end
                    methods=repmat({'missing body'},1,worms);quality=NaN(1,worms);costs=NaN(1,worms);
                    [~,trackingOrder]=sort(f-lastSeen);
                    for w=trackingOrder
                        correction=find([obj.bodyCorrections.Frame]==obj.frameNumbers(f) & [obj.bodyCorrections.WormID]==w,1);
                        if ~isempty(correction)
                            body=obj.bodyCorrections(correction).Body;methods{w}='manual correction';
                            models(w).Length=sum(vecnorm(diff(body),2,2));
                            models(w).LengthEstimate=models(w).Length;
                            models(w).Background=sleepSelectBackground(obj.image,body,obj.trackingBackground,obj.contrastThreshold.Value);
                            models(w).HistoryFrame=obj.frameNumbers(f);
                            models(w).Velocity=[0 0];
                        elseif f==first
                            body=bodies{w};methods{w}='initial body';
                        else
                            gap=f-lastSeen(w);
                            seenRow=find(isfinite(obj.positions(:,1,w)),1,'last');
                            observationGap=max(1,numel(obj.analyzedFrames));
                            if ~isempty(seenRow),observationGap=numel(obj.analyzedFrames)+1-seenRow;end
                            models(w).FrameGap=observationGap;
                            elapsedSinceSeen=obj.frameTimes(f)-obj.frameTimes(lastSeen(w));
                            models(w).PoseGap=max(observationGap,elapsedSinceSeen/0.25);
                            if observationGap>10&&elapsedSinceSeen>5
                                % After a prolonged loss, image similarity cannot
                                % establish which animal owns the old ID.
                                body=[];methods{w}='manual correction needed';
                            else
                                % Old motion becomes unreliable during a long loss.
                                % Bound extrapolation to three analysis intervals;
                                % the wider search still covers nearby reversals.
                                drift=models(w).Velocity*min(max(0,gap-1),3*sampleStep);
                                drift=drift*min(1,models(w).Length/max(eps,norm(drift)));
                                models(w).Prediction=bodies{w}+drift;
                                % Do not reacquire an animal already owned by another ID.
                                models(w).Occupied={};models(w).ExclusionRadius=min(12,obj.runBodyWidth/2);
                                for other=setdiff(1:worms,w)
                                    if ~any(isfinite(obj.positions(:,1,other))),continue;end
                                    if ~isempty(proposed{other})
                                        models(w).Occupied{end+1}=proposed{other};
                                    elseif observationGap>1&&lastSeen(other)>lastSeen(w)&&f-lastSeen(other)<=2*sampleStep
                                        % A brief failed fit does not release that ID's
                                        % body for a long-missing worm to claim.
                                        models(w).Occupied{end+1}=bodies{other};
                                    end
                                end
                                searchStep=min(max(obj.maxStep.Value,models(w).Length),obj.maxStep.Value*sqrt(gap));
                                models(w).RawAppearance=rawAppearance;
                                if isempty(models(w).Background),models(w).Appearance=rawAppearance;
                                else,models(w).Appearance=foregroundAppearance;end
                                [body,costs(w),methods{w}]=sleepFitBody(obj.image,bodies{w},models(w),searchStep,obj.contrastThreshold.Value,reference{w},@() obj.checkStop());
                            end
                        end
                        if ~isempty(body)&&obj.roiExists(obj.rect_handle)
                            r=obj.rect_handle.Position;
                            if any(body(:,1)<r(1)|body(:,1)>r(1)+r(3)|body(:,2)<r(2)|body(:,2)>r(2)+r(4)),body=[];end
                        end
                        if ~isempty(body)
                            proposed{w}=body;currentPixels{w}=sleepBodyRegion(body,size(obj.image),obj.runBodyWidth/2);
                        else
                            if ~startsWith(methods{w},'ambiguous')&&~ismember(methods{w},{'uncertain posture change','manual correction needed'}),methods{w}='missing body';end
                            quality(w)=NaN;costs(w)=NaN;
                        end
                    end
                    if obj.checkStop(),break;end
                    % Reject shared identity/merged bodies. Small contacts are
                    % handled by excluding shared pixels during measurement.
                    collided=false(1,worms);
                    for w=1:worms
                        for k=w+1:worms
                            shared=numel(intersect(currentPixels{w},currentPixels{k}));
                            smaller=min(numel(currentPixels{w}),numel(currentPixels{k}));
                            if smaller>0&&shared/smaller>0.55,collided([w k])=true;end
                        end
                    end
                    for w=find(collided),proposed{w}=[];currentPixels{w}=[];methods{w}='ambiguous shared body';quality(w)=NaN;costs(w)=NaN;end
                    row=numel(obj.analyzedFrames)+1;obj.analyzedFrames(row)=obj.frameNumbers(f);
                    obj.analyzedTimes(row)=obj.frameTimes(f)-obj.frameTimes(first);
                    obj.positions(row,1:2,1:worms)=NaN;obj.areas(row,1:worms)=NaN;obj.bodyLengths(row,1:worms)=NaN;obj.pointQuality(row,:)=quality;obj.fitCosts(row,:)=costs;
                    obj.measuredActivityPct(row,1:worms)=NaN;obj.changedPixels(row,1:worms)=NaN;
                    obj.supportPixels(row,1:worms)=NaN;obj.meanPixelChange(row,1:worms)=NaN;
                    brightnessShift=0;
                    if row>1,brightnessShift=median(double(obj.image(:))-double(previousImage(:)));end
                    for w=1:worms
                        body=proposed{w};obj.boundaries{row,w}=zeros(0,2);obj.centerlines{row,w}=body;obj.detectionStatus{row,w}=methods{w};
                        obj.activityStatus{row,w}='missing body';if row==1,obj.activityStatus{row,w}='baseline';end
                        if ~isempty(body)
                            obj.positions(row,:,w)=mean(body,1);obj.areas(row,w)=numel(currentPixels{w});
                            obj.bodyLengths(row,w)=sum(vecnorm(diff(body),2,2));
                            models(w).Length=obj.bodyLengths(row,w);
                            % A recent average follows stretch/contraction without
                            % letting one truncated fit redefine the whole animal.
                            models(w).LengthEstimate=0.8*models(w).LengthEstimate+0.2*models(w).Length;
                            mask=false(size(obj.image));mask(currentPixels{w})=true;edge=bwboundaries(mask,'noholes');
                            obj.boundaries{row,w}=edge{1}(:,[2 1]);
                            bodies{w}=body;reference{w}=obj.image;lastSeen(w)=f;
                            if isempty(models(w).Background),models(w).ReferenceAppearance=rawAppearance;
                            else,models(w).ReferenceAppearance=foregroundAppearance;end
                            seen=find(isfinite(obj.positions(:,1,w)) & obj.analyzedFrames(:)>=models(w).HistoryFrame);
                            if strcmp(methods{w},'manual correction')
                                models(w).Velocity=[0 0];
                            elseif numel(seen)>=6
                                past=seen(end-5);pastFrame=find(obj.frameNumbers==obj.analyzedFrames(past),1);
                                models(w).Velocity=(mean(body,1)-obj.positions(past,:,w))/(f-pastFrame);
                            end
                        elseif f==first
                            reference{w}=obj.image;
                        end
                        if row>1
                            delta=obj.positions(row,:,w)-obj.positions(row-1,:,w);obj.speed_vector(row-1,w)=hypot(delta(1),delta(2));
                            others=setdiff(1:worms,w);foreign=[];
                            for k=others,foreign=[foreign;currentPixels{k};previousPixels{k}];end
                            [obj.measuredActivityPct(row,w),obj.changedPixels(row,w),obj.supportPixels(row,w),obj.meanPixelChange(row,w),obj.activityStatus{row,w}]= ...
                                sleepPixelActivity(previousImage,obj.image,previousPixels{w},currentPixels{w},foreign,obj.runPixelThreshold,brightnessShift);
                            if startsWith(methods{w},'ambiguous')||ismember(methods{w},{'uncertain posture change','manual correction needed'})
                                obj.activityStatus{row,w}=methods{w};
                            end
                        end
                    end
                    previousImage=obj.image;previousPixels=currentPixels;
                    obj.refreshPreview();obj.updatePlot();
                    obj.statusLabel.Text=sprintf('Frame %d: %d/%d selected frames analyzed, %d/%d bodies tracked (%.1f s).',obj.frameNumbers(f),numel(obj.analyzedFrames),numel(indices),sum(~cellfun('isempty',proposed)),worms,obj.frameTimes(f));
                    estimated=sum(~isfinite(obj.measuredActivityPct(row,:)));
                    if row>1&&estimated>0,obj.statusLabel.Text=sprintf('%s %d activity values filled automatically.',obj.statusLabel.Text,estimated);end
                    drawnow;
                end
            catch ME
                if ~isvalid(obj),return;end
                if ~strcmp(ME.identifier,'SleepAnalysis:Cancelled')
                    obj.lastError=ME.message;if isgraphics(obj.gui),uialert(obj.gui,ME.message,'Analysis stopped');end
                end
            end
            if isvalid(obj)&&isgraphics(obj.gui)&&isempty(obj.lastError)
                if isempty(obj.analyzedFrames),index=first;else,index=find(obj.frameNumbers==obj.analyzedFrames(end),1);end
                obj.readFrame(index,true,false);obj.refreshPreview();obj.updatePlot();missing=sum(~isfinite(obj.measuredActivityPct(2:end,:)),'all');
                if obj.stopRequested,prefix='Stopped. ';else,prefix='';end
                obj.statusLabel.Text=sprintf('%s%d frames analyzed; %d activity values filled automatically after baseline. Value types are shown in the table and export.',prefix,numel(obj.analyzedFrames),missing);
            end
        end
        function requestStop(obj)
            obj.stopRequested=true;
            if isgraphics(obj.gui)
                obj.fastbtn.Value=false;obj.fastbtn.Text='Stopping...';
                obj.statusLabel.Text='Stopping analysis; keeping completed frames.';
            end
        end
        function tf=checkStop(obj)
            % Process button events during fitting, not only after a whole frame.
            drawnow limitrate;
            tf=~isvalid(obj);
            if ~tf
                tf=~isgraphics(obj.gui)||obj.stopRequested||~obj.fastbtn.Value;
                if tf,obj.stopRequested=true;end
            end
        end
        function finishAnalysis(obj)
            if ~isvalid(obj),return;end
            obj.analysisRunning=false;obj.refineTargets=[];
            if isgraphics(obj.gui)
                obj.fastbtn.Value=false;obj.updateAnalysisButton();
                set(obj.controls(isgraphics(obj.controls)),'Enable','on');
                if obj.roiExists(obj.rect_handle),obj.rect_handle.InteractionsAllowed='all';end
            end
        end
        function updatePlot(obj,~,~)
            [obj.activityPct,obj.activitySource]=sleepFillActivity(obj.measuredActivityPct,obj.analyzedTimes);
            elapsed=obj.analyzedTimes(:);cla(obj.ax2);hold(obj.ax2,'on');names=cell(1,2*numel(obj.seeds));
            data=cell(numel(elapsed),1+2*numel(obj.seeds));data(:,1)=num2cell(elapsed);
            for w=1:numel(obj.seeds)
                names{w}=sprintf('W%d activity %%',w);names{numel(obj.seeds)+w}=sprintf('W%d value type',w);
                if ~isempty(obj.activityPct)
                    data(:,w+1)=num2cell(obj.activityPct(:,w));data(:,numel(obj.seeds)+w+1)=obj.activitySource(:,w);
                    filled=~isfinite(obj.measuredActivityPct(:,w));filled(1)=false;
                    plot(obj.ax2,elapsed(filled),obj.activityPct(filled,w),'x','Color',obj.trackColor(w),'HandleVisibility','off');
                end
                if ~isempty(obj.activityPct),plot(obj.ax2,elapsed,obj.activityPct(:,w),'-','Color',obj.trackColor(w),'DisplayName',sprintf('W%d',w));end
            end
            if ~isempty(obj.activityPct),legend(obj.ax2,'show','Location','best');end
            xlabel(obj.ax2,'Time from start (s)');ylabel(obj.ax2,'Changed pixels in body region (%)');finiteActivity=obj.activityPct(isfinite(obj.activityPct));
            if isempty(finiteActivity),top=5;else,top=min(100,max(5,1.15*max(finiteActivity)));end
            title(obj.ax2,'x markers = automatically filled values');
            obj.ax2.YLim=[0 top];
            obj.ax2.XLim=[0 max([1;elapsed])];obj.dataTable.ColumnName=[{'Time (s)'} names];obj.dataTable.Data=data;
        end
        function results=resultsTable(obj)
            if isempty(obj.analyzedFrames),error('SleepAnalysis:NoResults','Run an analysis before exporting.');end
            [obj.activityPct,obj.activitySource]=sleepFillActivity(obj.measuredActivityPct,obj.analyzedTimes);
            count=numel(obj.analyzedFrames);worms=numel(obj.seeds);
            frame=repmat(obj.analyzedFrames(:),worms,1);seconds=repmat(obj.analyzedTimes(:),worms,1);
            deltaTime=repmat([NaN;diff(obj.analyzedTimes(:))],worms,1);ids=reshape(repelem((1:worms)',count),[],1);
            x=reshape(obj.positions(:,1,:),[],1);y=reshape(obj.positions(:,2,:),[],1);
            displacement=NaN(count,worms);if count>1,displacement(2:end,:)=obj.speed_vector;end
            results=table(frame,seconds,deltaTime,ids,x,y,displacement(:),obj.bodyLengths(:),obj.changedPixels(:),obj.supportPixels(:), ...
                obj.activityPct(:),obj.meanPixelChange(:),obj.detectionStatus(:),obj.activityStatus(:),repmat(obj.runPixelThreshold,count*worms,1), ...
                'VariableNames',{'Frame','Time_s','DeltaTime_s','WormID','X_px','Y_px','Displacement_px','BodyLength_px', ...
                'Changed_pixels','Compared_pixels','Activity_percent','Mean_abs_pixel_change','Tracking_status','Activity_status','Pixel_change_threshold'});
            results.Activity_source=obj.activitySource(:);
            results.Activity_is_measured=isfinite(obj.measuredActivityPct(:));
            results.Body_region_area_px=obj.areas(:);
            results.Body_region_width_px=repmat(obj.runBodyWidth,count*worms,1);
            results.Reliable_point_fraction=obj.pointQuality(:);
            results.Image_fit_cost=obj.fitCosts(:);
            resolved=~cellfun('isempty',obj.centerlines(:));
            results.Centerline_status=repmat({'unresolved'},numel(resolved),1);
            results.Centerline_status(resolved)={'resolved'};
            for point=1:21
                px=NaN(count,worms);py=px;
                for w=1:worms
                    for f=1:count
                        if ~isempty(obj.centerlines{f,w}),px(f,w)=obj.centerlines{f,w}(point,1);py(f,w)=obj.centerlines{f,w}(point,2);end
                    end
                end
                results.(sprintf('BodyPoint%02d_X_px',point))=px(:);results.(sprintf('BodyPoint%02d_Y_px',point))=py(:);
            end
        end
        function exportCallback(obj,~,~)
            try
                results=obj.resultsTable();
                [file,folder]=uiputfile('*.csv','Save worm tracks','worm_pixel_activity.csv');
                if isequal(file,0),return;end
                writetable(results,fullfile(folder,file));obj.statusLabel.Text='Pixel activity and 21 body points per worm saved to CSV.';
            catch ME
                uialert(obj.gui,ME.message,'Export');
            end
        end
        function delete(obj)
            sleepRemoveCache(obj.videoCacheFolder);obj.videoCacheFolder='';
            if isgraphics(obj.gui),delete(obj.gui);end
        end
    end
end
function [field,fieldLabel]=sleepNumber(parent,row,label,value,limits)
line=uigridlayout(parent,[1 2]);line.Layout.Row=row;line.ColumnWidth={'1x',90};line.Padding=[0 0 0 0];
fieldLabel=uilabel(line,'Text',label);
field=uieditfield(line,'numeric','Value',value,'Limits',limits);
end

function sleepRemoveCache(folder)
if ~isempty(folder)&&startsWith(folder,fullfile(tempdir,'SleepAnalysis_'))&&isfile(fullfile(folder,'.sleepanalysis-cache'))
    rmdir(folder,'s');
end
end
