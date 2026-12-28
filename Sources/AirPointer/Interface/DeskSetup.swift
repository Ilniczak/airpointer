import AppKit

// The desk setup's window: one step at a time, with what the case feels as it slides, so a slide that didn't count says why.
// It opens when desk mode is switched on, and from Settings and Recalibrate on a desk. The session does the measuring; the
// window starts it once the case is connected and on the desk, and shows where it has got.
final class DeskSetupWindow:NSObject,NSWindowDelegate {
    let window=NSWindow(contentRect:NSRect(x:0,y:0,width:480,height:430),styleMask:[.titled,.closable,.miniaturizable],backing:.buffered,defer:false)
    private let liveSession:()->ClosedCaseSession?
    private weak var session:ClosedCaseSession?
    private let chip=StatusChip(),title=rkLabel("Set up the desk",22,.bold),instruction=rkWrap("",13)
    private let prompt=rkLabel("",30,.bold,.white),detail=rkWrap("",13,NSColor.white.withAlphaComponent(0.75),align:.center)
    private let meter=DeskPushMeter(),marks=rkLabel("",22,.regular,.white)
    private let primary=RemoteButton("Cancel",hint:"esc"),again=RemoteButton("Start Over",style:.secondary,height:32)
    private var timer:Timer?,finished=false,counted=0
    // Called when the setup ends: true once it set the desk up, false when cancelled.
    var onClose:((Bool)->Void)?

    init(session:@escaping()->ClosedCaseSession?){
        liveSession=session
        super.init()
        instruction.preferredMaxLayoutWidth=432;detail.preferredMaxLayoutWidth=380
        window.title="AirPointer · Desk Setup";window.delegate=self;window.isReleasedWhenClosed=false
        window.collectionBehavior=[.moveToActiveSpace,.fullScreenAuxiliary]
        let stage=RemoteSurface(HomePalette.stage,radius:12);stage.translatesAutoresizingMaskIntoConstraints=false
        let inner=rkVStack([prompt,detail,marks,meter],spacing:10,align:.centerX);inner.translatesAutoresizingMaskIntoConstraints=false
        stage.addSubview(inner)
        NSLayoutConstraint.activate([
            inner.centerXAnchor.constraint(equalTo:stage.centerXAnchor),inner.centerYAnchor.constraint(equalTo:stage.centerYAnchor),
            inner.widthAnchor.constraint(lessThanOrEqualTo:stage.widthAnchor,constant:-32),stage.heightAnchor.constraint(equalToConstant:200),
            meter.widthAnchor.constraint(equalToConstant:260),meter.heightAnchor.constraint(equalToConstant:10),
            detail.widthAnchor.constraint(equalToConstant:380),
        ])
        primary.target=self;primary.action=#selector(primaryClicked);primary.keyEquivalent="\u{1b}"
        again.target=self;again.action=#selector(startOver)
        let top=rkHStack([rkLabel("ON A DESK",11,.semibold,.secondaryLabelColor),rkSpacer(),chip],spacing:8)
        let actions=rkHStack([again,rkSpacer(),primary],spacing:10)
        let column=rkVStack([top,title,instruction,stage,rkSpacer(),actions],spacing:12)
        column.setCustomSpacing(16,after:top);column.setCustomSpacing(20,after:instruction)
        rkPin(column,in:window.contentView!,insets:NSEdgeInsets(top:20,left:24,bottom:20,right:24))
        for view in [top,instruction,stage,actions] as [NSView]{view.widthAnchor.constraint(equalTo:column.widthAnchor).isActive=true}
        window.setContentSize(NSSize(width:480,height:430));window.center()
        sync()
    }

    func show(){
        if !window.isVisible{finished=false;counted=0}
        sync();window.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true)
        if timer==nil{
            let tick=Timer(timeInterval:0.05,repeats:true){[weak self] _ in self?.sync()}
            RunLoop.main.add(tick,forMode:.common);timer=tick
        }
    }
    func windowWillClose(_ notification:Notification){
        timer?.invalidate();timer=nil
        if !finished{session?.cancelDeskSetup();onClose?(false)}
        session=nil
    }
    @objc private func primaryClicked(){
        if finished{window.close();return}
        session?.cancelDeskSetup();window.close()
    }
    @objc private func startOver(){
        finished=false;counted=0
        if let live=liveSession(),live.deskSetupReady{live.beginDeskSetup()}
        sync()
    }

    private func sync(){
        let live=liveSession()
        if let live,live !== session{session?.cancelDeskSetup();session=live}
        again.isHidden=true
        if finished{
            chip.set("Ready",live:true);rkSetText(title,"Try it")
            rkSetText(instruction,"Slide the case to move the pointer. Tap its top to click, lift its front or back to scroll, and tip it onto a side to switch spaces.")
            show(prompt:"✓",detail:"The desk is set up. If the pointer goes the wrong way, start over.",marks:"",level:nil)
            primary.title="Done";primary.hint="Return";primary.keyEquivalent="\r";again.isHidden=false
            return
        }
        primary.title="Cancel";primary.hint="esc";primary.keyEquivalent="\u{1b}"
        guard let live,live.deskMode else{
            chip.set("Off",dot:false);rkSetText(title,"Set up the desk")
            rkSetText(instruction,"Turn on Settings › On a desk › Use it like a mouse first.")
            show(prompt:"",detail:"",marks:"",level:nil);return
        }
        guard live.deskSetupReady else{
            chip.set("Not connected",dot:false);rkSetText(title,"Connect the case")
            rkSetText(instruction,"Connect your AirPods with fn ⌃ or the menu bar, close the lid, and lay the closed case on your desk. The setup starts by itself.")
            show(prompt:"",detail:"Waiting for the closed case…",marks:"",level:nil);return
        }
        if live.deskSetup==nil{live.beginDeskSetup()}
        guard let setup=live.deskSetup else{return}
        if setup.step == .done{
            live.finishDeskSetup();finished=true;onClose?(true);NSSound(named:"Glass")?.play();sync();return
        }
        // A slide that counted gets a sound, as the case is watched more than the window.
        let now=setup.aways.count+setup.rights.count
        if now>counted{NSSound(named:"Tink")?.play()}
        counted=now
        render(setup.step,count:setup.count,needed:setup.needed,level:setup.level,said:setup.step == .lay && setup.readings==0 ? "Waiting for the case’s motion…":setup.said,layProgress:setup.layProgress)
    }
    // One step of the setup, as the person sees it. Also used to render a preview.
    func render(_ step:ClosedCaseDeskSetup.Step,count:Int,needed:Int,level:Double,said:String?,layProgress:Double){
        again.isHidden=step == .lay
        let dots=String(repeating:"● ",count:count)+String(repeating:"○ ",count:max(0,needed-count))
        switch step {
        case .lay:
            chip.set("Step 1 of 3",dot:false);rkSetText(title,"Lay it flat")
            rkSetText(instruction,"Put the closed case flat on your desk, where you’ll slide it, and let go. AirPointer measures the desk while it lies still.")
            show(prompt:String(format:"%.0f%%",100*layProgress),detail:said ?? "Keep it still for a moment.",marks:"",level:nil)
        case .away:
            chip.set("Step 2 of 3",dot:false);rkSetText(title,"Slide it away from you")
            rkSetText(instruction,"A quick slide straight away from you, about a hand’s width, then back. Keep it flat on the desk, and stop between slides. Three slides teach which way is forward.")
            show(prompt:"↑ away",detail:said ?? "Slide away and back, then stop.",marks:dots,level:level)
        case .right:
            chip.set("Step 3 of 3",dot:false);rkSetText(title,"Slide it to the right")
            rkSetText(instruction,"The same quick slide, now to your right, then back. Two slides teach which way is right.")
            show(prompt:"→ right",detail:said ?? "Slide right and back, then stop.",marks:dots,level:level)
        case .done:
            break
        }
    }
    private func show(prompt text:String,detail line:String,marks dots:String,level:Double?){
        rkSetText(prompt,text);rkSetText(detail,line);rkSetText(marks,dots)
        marks.isHidden=dots.isEmpty;meter.isHidden=level==nil
        if let level{meter.level=level}
    }
}

// How hard the case is pushed along the desk now, against the push a slide needs to count.
final class DeskPushMeter:NSView {
    var level=0.0{didSet{if abs(level-oldValue)>0.001{needsDisplay=true}}}
    static let full=0.15
    override init(frame:NSRect){super.init(frame:frame);translatesAutoresizingMaskIntoConstraints=false;setAccessibilityElement(false)}
    required init?(coder:NSCoder){fatalError("init(coder:) is not used")}
    override func draw(_ dirtyRect:NSRect){
        let track=NSBezierPath(roundedRect:bounds,xRadius:bounds.height/2,yRadius:bounds.height/2)
        NSColor.white.withAlphaComponent(0.15).setFill();track.fill()
        let share=CGFloat(min(1,max(0,level/Self.full)))
        let firm=CGFloat(ClosedCaseDeskSetup.firm/Self.full)
        let fill=NSRect(x:0,y:0,width:bounds.width*share,height:bounds.height)
        (share>=firm ? NSColor.systemGreen:NSColor.white.withAlphaComponent(0.7)).setFill()
        NSBezierPath(roundedRect:fill,xRadius:bounds.height/2,yRadius:bounds.height/2).fill()
        NSColor.white.withAlphaComponent(0.6).setFill()
        NSRect(x:bounds.width*firm-1,y:0,width:2,height:bounds.height).fill()
    }
}
