import Foundation
import CoreGraphics
import JavaScriptCore

// Twist to scroll. While aiming, turn the closed case like a dial: clockwise scrolls one way and counterclockwise the other,
// further is faster, and turning it back stops it. It's a joystick without a spring, so there is no mode to be in.
// The twist is the turn about the way the case points, and the aim is measured without it (Grip.twist in Orientation.js),
// so aiming hardly turns it and twisting doesn't aim. Only a quick turn made mostly about that axis, by a hand that had
// settled with the pointer on the screen, away from how the case usually sits and from where the hand was lately, starts a
// scroll: aiming, re-gripping, picking the case up and turning it back don't. Back at any of those places stops it again.
// Angles are in degrees, times in sensor seconds, speeds in points a second.
struct ClosedCaseScroll {
    // began: scroll at the pointer from when the hand settled before the twist, and hold it there. ended: let it go, and why.
    enum Event:Equatable{case began(at:CGPoint),ended(String)}
    // A settled hand turns under calmTwist and aims under calmAim (smoothed over rateSmoothing) for calmFor.
    static let calmTwist=10.0,calmAim=30.0,calmFor=0.15,rateSmoothing=0.06
    // A twist of engage from where the hand settled, kept for engageFor and reached within `within`, scrolls if the aim moved
    // at most aimShare of it, on a straight path, and the case turned fromNeutral away from how it sits. Pointing alone turns
    // the case 20–30° at times, aiming along by 0.4 of it with some grips (Tests/TapFixtures.csv), so it's the aim that tells
    // the two apart, at whatever size or speed. More than mostTwist at once is a pick-up or a re-grip.
    static let engage=18.0,engageFor=0.04,within=1.5,aimShare=0.4,bendFloor=2.5,bendShare=0.2,fromNeutral=12.0,mostTwist=60.0
    // The speed starts past letGo. Back within stopWithin of the start, of how the case usually sits or of where the hand was,
    // for letGoFor and turning under calmTwist, stops it: closer than that it scrolls under 10 points a second, which looks
    // stopped. Aiming aimAway from where it started stops it too, not counting what the twist itself moves the aim: a hand
    // that twists a little off the case's axis aims along with it, more the further it turns.
    static let letGo=8.0,stopWithin=10.0,letGoFor=0.15,aimAway=20.0
    // How the case usually sits follows the hold while it stays within neutralBand, or wherever the hand stays unless a scroll
    // was stopped by a tap, aiming away or a drop less than stayMemory ago, over neutralTime, and never while scrolling.
    static let neutralBand=15.0,neutralTime=5.0
    // After a scroll is stopped any other way, the next one waits for the twist to come back or the hand to settle for waitFor.
    static let waitFor=1.0
    // The hand stays where the twist keeps within stayBand for waitFor, and where it had settled before a twist that didn't
    // scroll only for going toward how the case usually sits, or back, or not for long enough. Twisting back to such a place
    // within stayMemory of leaving it is going back, and so is twisting back, within stopMemory, to where a scroll had started
    // that was stopped any other way or away from there. While that's pending, where the hand keeps the stopped twist isn't a
    // place it stays: twisting there again is a new scroll.
    static let stayBand=3.0,stayMemory=15.0,stopMemory=60.0
    // A case lying on something turns less than restSpread about its average over restFor. In a hand, tremor keeps it over
    // 0.86°/s (on a table it reads 0.1–0.3°/s), so a twist starting within restGap of lying still is the case being picked up.
    static let restSpread=0.5,restFor=0.5,restGap=0.25
    // Across a drop over 0.2 s the orientation code holds the pose, so a turn made then is lost.
    static let maximumGap=0.2
    // gain·(twist−letGo)² points a second, up to fastest, rising by at most speedUp a second and falling at once. Near another
    // place that would stop it, it's at most taper times the speed counted from there.
    static let gain=2.5,fastest=3000.0,speedUp=8000.0,taper=1.5

    private struct Sample{let t:Double;let twist:Double;let aim:SIMD2<Double>}
    private var last:Sample?,calmSince:Double?,twistRate=0.0,aimRate=0.0
    // Where the hand last settled, and the twist since then.
    private var base:(sample:Sample,point:CGPoint,onScreen:Bool)?
    private var path:[SIMD3<Double>]=[],widest=0.0,engageSince:Double?,peak:(twist:Double,why:String,homeward:Bool)?
    private var waiting:Double?,rates:[(t:Double,rate:SIMD3<Double>)]=[],restedAt = -Double.infinity
    private(set) var neutral=0.0
    // Where the twist has kept since when; the places the hand stayed, and when it was last there; and where a scroll stopped
    // any other way, or away from its start, had started, the twist it was stopped at if it was stopped, and when, until the
    // hand settles back where it started.
    private var still:(twist:Double,since:Double)?,stays:[(twist:Double,seen:Double)]=[],stoppedFrom:(twist:Double,at:Double?,t:Double)?
    // While scrolling: where it started, which way, how far the aim moves with each degree of twist, whether it started from a
    // stopped scroll's twist, and since when the twist has been back.
    private var origin:Sample?,direction=0.0,coupling=SIMD2<Double>.zero,fromStop=false,backSince:Double?
    private(set) var velocity=0.0
    var scrolling:Bool{origin != nil}
    // How scrolls began, and why the biggest twist since the hand settled didn't scroll, for the session log. The reader empties it.
    var notes:[String]=[]

    static func speed(_ twist:Double)->Double{min(fastest,gain*pow(max(0,abs(twist)-letGo),2))}
    static func turn(_ degrees:Double)->Double{degrees.remainder(dividingBy:360)}
    private static func length(_ v:SIMD2<Double>)->Double{(v*v).sum().squareRoot()}
    private static func length(_ v:SIMD3<Double>)->Double{(v*v).sum().squareRoot()}

    // One motion batch: its newest time, the twist and aim from Grip.twist, whether that aim is on the screen, where the
    // pointer is, and whether a scroll may run (pointing, the setting on, no tap being checked or learned).
    mutating func feed(at t:Double,twist:Double,aim:SIMD2<Double>,onScreen:Bool,point:CGPoint,allowed:Bool)->[Event]{
        guard t.isFinite,twist.isFinite,aim.x.isFinite,aim.y.isFinite else{return []}
        let now=Sample(t:t,twist:twist,aim:aim)
        guard let last else{self.last=now;return []}
        let dt=t-last.t
        guard dt>0 else{return []}
        self.last=now
        if dt>Self.maximumGap{calmSince=nil;twistRate=0;aimRate=0;base=nil;rates=[];still=nil;forget();return stop("motion dropped")}
        let rate=SIMD3(Self.turn(twist-last.twist),aim.x-last.aim.x,aim.y-last.aim.y)/dt,k=1-exp(-dt/Self.rateSmoothing)
        twistRate+=k*(rate.x-twistRate);aimRate+=k*(Self.length(SIMD2(rate.y,rate.z))-aimRate)
        rates.append((t,rate));while let first=rates.first,t-first.t>Self.restFor{rates.removeFirst()}
        if rates.count>=5,t-rates[0].t>=Self.restFor*0.8{
            let mean=rates.reduce(SIMD3<Double>.zero){$0+$1.rate}/Double(rates.count)
            if (rates.reduce(0.0){$0+(($1.rate-mean)*($1.rate-mean)).sum()}/Double(rates.count)).squareRoot()<=Self.restSpread{restedAt=t}
        }
        calmSince=abs(twistRate)<=Self.calmTwist && aimRate<=Self.calmAim ? calmSince ?? t:nil
        let settled=calmSince.map{t-$0} ?? 0
        if let origin{return scroll(now,from:origin,dt:dt,point:point,onScreen:onScreen,allowed:allowed)}
        // Where a hand, not a table, keeps the twist for waitFor is where it stays.
        if calmSince==nil || restedAt>=t-Self.restFor{still=nil}
        else if let still,abs(Self.turn(twist-still.twist))<=Self.stayBand{if t-still.since>=Self.waitFor,!kept(still.twist){stay(still.twist,at:t)}}
        else{still=(twist,t)}
        stays.removeAll{t-$0.seen>Self.stayMemory}
        if let from=stoppedFrom,t-from.t>Self.stopMemory || settled>=Self.calmFor && abs(Self.turn(twist-from.twist))<=Self.stopWithin{stoppedFrom=nil}
        let off=Self.turn(twist-neutral),staying=still.map{t-$0.since>=Self.waitFor} ?? false,stopped=stoppedFrom.map{$0.at != nil && t-$0.t<=Self.stayMemory} ?? false
        if abs(off)<=Self.neutralBand || staying && !stopped{neutral=Self.turn(neutral+off*min(1,dt/Self.neutralTime))}
        if let waiting,abs(Self.turn(twist-waiting))<=Self.letGo || settled>=Self.waitFor{self.waiting=nil}
        if settled>=Self.calmFor{forget();base=(now,point,onScreen)}
        guard let base,t-base.sample.t<=Self.within else{forget();return []}
        let turned=Self.turn(twist-base.sample.twist),moved=aim-base.sample.aim,offset=SIMD3(turned,moved.x,moved.y)
        path.append(offset);widest=max(widest,Self.length(moved))
        let other:String?=abs(turned)<Self.engage ? "too small":!allowed ? "not pointing, or off in Settings":
            waiting != nil ? "the last scroll’s twist hadn’t come back":!base.onScreen ? "aimed off the screen":
            restedAt>=base.sample.t-Self.restGap ? "picked up from lying still":
            abs(turned)>Self.mostTwist ? "too far at once":widest>Self.aimShare*abs(turned) ? String(format:"the aim moved %.0f°",widest):
            bend(offset)>max(Self.bendFloor,Self.bendShare*Self.length(offset)) ? "not one straight turn":nil
        let why=other ?? (Self.turn(twist-neutral)*(turned<0 ? -1:1)<Self.fromNeutral ? "toward how the case usually sits":
            was(twist,within:Self.stopWithin+1) ? "back where the hand was":nil)
        if abs(turned)>=max(12,peak?.twist ?? 0),widest<=abs(turned){peak=(abs(turned),why ?? "",other==nil && !kept(base.sample.twist))}
        guard why==nil else{engageSince=nil;return []}
        let since=engageSince ?? t;engageSince=since
        guard t-since>=Self.engageFor else{return []}
        notes.append(String(format:"began: twist %.0f° in %.0f ms, the aim moved %.1f°",turned,1e3*(t-base.sample.t),widest))
        origin=base.sample;direction=turned<0 ? -1:1;coupling=moved/turned;fromStop=stoppedFrom != nil
        backSince=nil;still=nil;peak=nil;path=[];widest=0;engageSince=nil
        return [.began(at:base.point)]
    }
    private mutating func scroll(_ now:Sample,from origin:Sample,dt:Double,point:CGPoint,onScreen:Bool,allowed:Bool)->[Event]{
        let turned=Self.turn(now.twist-origin.twist)
        guard allowed else{return stop("stopped")}
        guard Self.length(now.aim-origin.aim-coupling*turned)<=Self.aimAway else{return stop("aimed away")}
        // Once back, it stays back until a little further out, so a hand resting at the edge doesn't flicker in and out.
        if let why=home(now.twist,turned:turned,slack:backSince==nil ? 0:1){
            let since=backSince ?? now.t;backSince=since;velocity=0
            // Back for letGoFor and no longer turning: a turn through to the other side faster than calmTwist passes on.
            guard now.t-since>=Self.letGoFor,abs(twistRate)<=Self.calmTwist else{return []}
            // Stopped away from where it started, going back there later is going back too, unless that was a stopped twist.
            if abs(turned)>Self.stopWithin+1,!fromStop{stoppedFrom=(origin.twist,nil,now.t)}
            ending(now,from:origin);self.origin=nil;backSince=nil;base=(now,point,onScreen)
            return [.ended(why)]
        }
        backSince=nil
        // Turning through to the other side reverses it, building up again from a standstill. Easing back toward how the case
        // usually sits, or where the hand was, slows it down well before that stops it, so a slow scroll is there to hold.
        let way:Double=turned<0 ? -1:1
        var past=abs(turned)
        for place in [neutral]+stays.map({$0.twist})+[stoppedFrom?.twist].compactMap({$0}){
            let beyond=Self.turn(now.twist-place)*way
            if beyond>0{past=min(past,beyond)}
        }
        let target=way*min(Self.speed(turned),Self.taper*Self.speed(past)),rise=Self.speedUp*dt
        velocity=target*velocity<=0 ? max(-rise,min(rise,target)):abs(target)>abs(velocity) ? velocity+max(-rise,min(rise,target-velocity)):target
        return []
    }
    // Why the twist is back, if it is: where it started, where the hand was, or how the case usually sits, which a turn
    // through to the other side must also get past to scroll that way.
    private func home(_ twist:Double,turned:Double,slack:Double)->String?{
        let hold=Self.turn(twist-neutral),near=Self.stopWithin+slack
        return abs(turned)<=near ? "turned back":was(twist,within:near) ? "back where the hand was":
            abs(hold)<=near || turned*direction<0 && hold*(turned<0 ? -1:1)<Self.fromNeutral+slack ? "back to how the case usually sits":nil
    }
    // Whether `twist` is the twist a scroll was stopped at, kept since: not a place the hand stays, so twisting there is a scroll.
    private func kept(_ twist:Double)->Bool{stoppedFrom?.at.map{abs(Self.turn(twist-$0))<=Self.stopWithin} ?? false}
    // Whether the twist is back where the hand stayed lately, or where a scroll had started that stopped away from there.
    private func was(_ twist:Double,within:Double=stopWithin)->Bool{
        (stays.map{$0.twist}+[stoppedFrom?.twist].compactMap{$0}).contains{abs(Self.turn(twist-$0))<=within}
    }
    // The hand stays at `twist`: still a place it stayed before, which keeps where that was so that small steps can't walk
    // it away, or a new one.
    private mutating func stay(_ twist:Double,at t:Double){
        if let i=stays.firstIndex(where:{abs(Self.turn(twist-$0.twist))<=Self.stopWithin}){stays[i].seen=t}else{stays.append((twist,t))}
    }
    // Ends a scroll at once: a tap, a pause, aiming away, a drop. The next one waits for the twist to come back first, and
    // where it started stays a place to go back to; for a scroll from a stopped twist, that's still where the first one started.
    mutating func stop(_ why:String)->[Event]{
        guard let origin else{return []}
        if let last{ending(last,from:origin)}
        stoppedFrom=(fromStop ? stoppedFrom?.twist ?? origin.twist:origin.twist,last?.twist,last?.t ?? origin.t)
        self.origin=nil;velocity=0;backSince=nil;waiting=origin.twist;base=nil
        return [.ended(why)]
    }
    // Where an ending scroll had got to, for the session log.
    private mutating func ending(_ now:Sample,from origin:Sample){
        let turned=Self.turn(now.twist-origin.twist)
        notes.append(String(format:"end: twist %.0f° from the start, the aim %.1f° off it beyond the twist's own",turned,Self.length(now.aim-origin.aim-coupling*turned)))
    }
    // Motion stopped arriving: scroll nothing until it's back, then build up again.
    mutating func stall(){velocity=0}
    // The twist since the hand settled is over: note why it didn't scroll, if it nearly was one. One that only went toward how
    // the case sits, or back, or not for long enough, leaves where it started as where the hand was, so turning back isn't a scroll.
    private mutating func forget(){
        if let peak{
            notes.append(String(format:"not started: twist %.0f°, %@",peak.twist,peak.why.isEmpty ? "not held":peak.why))
            if peak.twist>=Self.engage,peak.homeward,let base,let t=last?.t{stay(base.sample.twist,at:t)}
        }
        path=[];widest=0;engageSince=nil;peak=nil
    }
    // How far the twist's path strayed from the straight line to where it is now.
    private func bend(_ now:SIMD3<Double>)->Double{
        let size=Self.length(now)
        guard size>0 else{return 0}
        let along=now/size
        return path.map{Self.length($0-along*($0*along).sum())}.max() ?? 0
    }
}

// With twist to scroll or flicks on, a tap's click waits until `wait` after the tap began: a sharp twist can jolt the case
// like a tap on its front, but it keeps turning, where a tap turns the case 3.5° at most and springs back
// (Tests/TapFixtures.csv). So a click is dropped once the case has turned `limit` about the way it points. Times are sensor
// seconds, angles degrees.
struct ClosedCaseClickCheck {
    struct Click:Equatable{var point:CGPoint;var since:Double;var jolt:Double;var repeated:Bool}
    enum Decision:Equatable{case click(Click,turned:Double),drop(Click,turned:Double),aimed(Click,moved:Double)}
    // afterBatch: however a batch was cut, the wait runs this far past the newest sample of the tap's batch. A tap moves the
    // aim a degree or two, while a flick setting off from a still hand jolts the case like a tap and is already aiming
    // further, so a tap whose aim moves aimLimit degrees from where it was is dropped too.
    static let wait=0.09,limit=6.0,afterBatch=0.04,aimLimit=4.5
    private var twists:[(t:Double,twist:Double,aim:SIMD2<Double>?)]=[]
    private var pending:(click:Click,before:Double?,aim:SIMD2<Double>?,until:Double,turned:Double,moved:Double)?
    var waiting:Bool{pending != nil}

    // A tap to check, from a batch whose newest sample is at `latest`. One still waiting is decided now, on what's known.
    mutating func tap(_ click:Click,latest:Double)->[Decision]{
        let earlier=decide(at:nil),before=twists.last{$0.t<=click.since}
        // The aim is measured from the read just before the tap or, after a gap in the reads, from the first one after it.
        pending=(click,before?.twist,before.flatMap{click.since-$0.t<=Self.wait ? $0.aim:nil},max(click.since+Self.wait,latest+Self.afterBatch),0,0)
        return earlier
    }
    // Each batch's twist and aim: a waiting click is dropped as soon as the case has turned or aimed too far, and clicks once
    // the wait is over.
    mutating func twist(_ twist:Double,aim:SIMD2<Double>?=nil,at t:Double)->[Decision]{
        twists.append((t,twist,aim));while let first=twists.first,t-first.t>1{twists.removeFirst()}
        guard var pending else{return []}
        let before=pending.before ?? twist
        pending.before=before;pending.turned=max(pending.turned,abs(ClosedCaseScroll.turn(twist-before)))
        if let aim{let from=pending.aim ?? aim,d=aim-from;pending.aim=from;pending.moved=max(pending.moved,(d*d).sum().squareRoot())}
        self.pending=pending
        return decide(at:t)
    }
    private mutating func decide(at t:Double?)->[Decision]{
        guard let pending else{return []}
        if pending.turned>=Self.limit{self.pending=nil;return [.drop(pending.click,turned:pending.turned)]}
        if pending.moved>=Self.aimLimit{self.pending=nil;return [.aimed(pending.click,moved:pending.moved)]}
        guard t.map({$0>=pending.until}) ?? true else{return []}
        self.pending=nil;return [.click(pending.click,turned:pending.turned)]
    }
    // Decides a waiting click now, on what's known: the twist stopped arriving.
    mutating func flush()->[Decision]{decide(at:nil)}
    // Forgets a waiting click (pointing stopped) and the twists seen so far (the center moved).
    mutating func reset(){pending=nil;twists=[]}
}

func runClosedCaseScrollChecks(fixtures:URL?) throws {
    typealias Scroll=ClosedCaseScroll
    struct Run {
        var scroll:Scroll;var events:[(t:Double,event:Scroll.Event)]=[];var speeds:[(t:Double,v:Double)]=[]
        var began:[Double]{events.compactMap{if case .began=$0.event{return $0.t};return nil}}
        var ended:[String]{events.compactMap{if case .ended(let why)=$0.event{return why};return nil}}
        var held:CGPoint?{events.compactMap{if case .began(let at)=$0.event{return at};return nil}.first}
    }
    // Synthetic motion: `shape` gives the twist and aim at each time, with a held case's tremor of about 0.3° at 9 Hz. Each
    // batch feeds its newest sample, as the session does. Points carry the time, so the held point says when it was taken.
    func run(_ seconds:Double,rate:Double=100,batch:Int=1,onScreen:Bool=true,gap:ClosedRange<Double>?=nil,allowed:(Double)->Bool={_ in true},
             tremor:(Double)->Double={_ in 0.3},_ shape:(Double)->(Double,SIMD2<Double>))->Run{
        var result=Run(scroll:Scroll())
        let times=(0..<Int((seconds*rate).rounded())).map{Double($0)/rate}.filter{t in gap.map{!$0.contains(t)} ?? true}
        for index in stride(from:batch-1,to:times.count,by:batch){
            let t=times[index],(twist,aim)=shape(t),wobble=tremor(t)*sin(2 * .pi*9*t)
            let events=result.scroll.feed(at:t,twist:twist+wobble,aim:aim+SIMD2(wobble,-wobble)*0.7,onScreen:onScreen,point:CGPoint(x:t,y:0),allowed:allowed(t))
            result.events+=events.map{(t,$0)};result.speeds.append((t,result.scroll.velocity))
        }
        return result
    }
    func ease(_ x:Double)->Double{let s=min(1,max(0,x));return s*s*s*(10-15*s+6*s*s)}
    // A twist to `angle` over `turning` from 1 s, held until `back`, then turned back. A hand whose turn is `axis` degrees off
    // the case's own axis aims a little as it twists.
    func twist(_ angle:Double,over turning:Double=0.3,back:Double=2.3,axis:Double=0)->(Double)->(Double,SIMD2<Double>){
        {t in
            let amount=angle*(ease((t-1)/turning)-ease((t-back)/turning))
            return (amount*cos(axis * .pi/180),SIMD2(amount*sin(axis * .pi/180),0))
        }
    }
    // Grip.twist splits a turn exactly: the part about the way the case points is the twist and the rest is the aim.
    let grip=try makeClosedCaseMotionContext()
    let split=grip.evaluateScript("""
    (function(){const g=new Grip({right:[0.3,0,0],up:[0,0.3,0],gravity:[0,0,1]}),none=new Grip().twist([1,0,0,0]);g.recenter([1,0,0,0],[0,0,1],true);
     const aim=[Math.cos(.1),Math.sin(.1),0,0],turn=[Math.cos(.15),0,0,Math.sin(.15)];
     return {none,still:g.twist([1,0,0,0]),turn:g.twist(turn),aim:g.twist(aim),both:g.twist(multiply(aim,turn))};})()
    """)?.toDictionary() as? [String:Any]
    func near(_ value:Any?,_ expected:[Double])->Bool{(value as? [Double]).map{$0.count==expected.count && zip($0,expected).allSatisfy{abs($0-$1)<1e-9}} ?? false}
    let degrees=180/Double.pi
    guard grip.exception==nil,split?["none"] is NSNull,near(split?["still"],[0,0,0,0,0]),near(split?["turn"],[0.3*degrees,0,0,0,0]),
          near(split?["aim"],[0,0.2*degrees,0,2.0/3,0]),near(split?["both"],[0.3*degrees,0.2*degrees,0,2.0/3,0]) else{
        throw LessonError.message("The twist about the way the case points, and the aim without it, came out wrong: \(String(describing:split)).")
    }
    let still=run(3){_ in (0,.zero)}
    guard still.events.isEmpty,still.speeds.allSatisfy({$0.v==0}) else{throw LessonError.message("A still case must not scroll.")}
    let down=run(4,twist(-25))
    guard down.began.count==1,down.began[0]>1,down.began[0]<=1.35,down.ended==["turned back"],let held=down.held,held.x<1.1,
          let end=down.events.last?.t,end<=2.6+0.25 else{
        throw LessonError.message("A clockwise twist must scroll once, soon, at the pointer from before it, until it's turned back.")
    }
    let holding=down.speeds.filter{$0.t>1.6 && $0.t<2.25}
    guard !holding.isEmpty,holding.allSatisfy({abs($0.v+Scroll.speed(25))<60}) else{throw LessonError.message("Holding a 25° twist must scroll at a steady speed.")}
    let up=run(4,twist(20,over:0.25))
    guard up.began.count==1,up.speeds.contains(where:{$0.v>0}),!up.speeds.contains(where:{$0.v<0}) else{throw LessonError.message("A counterclockwise twist must scroll the other way.")}
    guard run(4,twist(-25,axis:20)).began.count==1 else{throw LessonError.message("A twist about an axis 20° off the case's own must still scroll.")}
    let aiming=run(4){t in (0,SIMD2(25*(ease((t-1)/0.3)-ease((t-2.3)/0.3)),0))}
    guard aiming.events.isEmpty,run(4,twist(-30,axis:50)).events.isEmpty else{throw LessonError.message("Aiming, or turning about another axis, must not scroll.")}
    let wandering=run(4){t in (twist(-25)(t).0,SIMD2(t>1 && t<1.3 ? 9*sin(.pi*(t-1)/0.3):0,0))}
    guard wandering.events.isEmpty else{throw LessonError.message("A twist while the aim swings out and back must not scroll.")}
    for hold in [1.0,3.0,8.0]{
        let slow=run(4.5+hold){t in (t<1 ? 0:t<3.5 ? -8*(t-1):t<3.5+hold ? -20:-20*(1-ease((t-3.5-hold)/0.3)),.zero)}
        guard slow.events.isEmpty else{throw LessonError.message("A slow twist, held \(hold) s and turned back quickly, must not scroll either way.")}
    }
    guard run(4,twist(-12)).events.isEmpty,run(3,{t in (t>1 && t<1.03 ? 3.6:0,.zero)}).events.isEmpty else{
        throw LessonError.message("A small twist, or a tap's turn, must not scroll.")
    }
    let through=run(5){t in (-25*ease((t-1)/0.3)+50*ease((t-1.8)/0.5)-25*ease((t-2.8)/0.3),.zero)}
    guard through.began.count==1,through.ended==["turned back"],through.speeds.contains(where:{$0.v<0}),through.speeds.contains(where:{$0.v>0}) else{
        throw LessonError.message("Turning through to the other side must scroll back without stopping.")
    }
    let starts=[(50.0,1),(100,1),(100,4),(200,1),(200,8)].compactMap{run(4,rate:$0.0,batch:$0.1,twist(-25)).began.first}
    guard starts.count==5,starts.max()!-starts.min()!<=0.06 else{throw LessonError.message("A twist must scroll at about the same moment at any rate and batch size.")}
    let dropped=run(4,gap:1.8...2.1,twist(-25)),brief=run(4,gap:1.8...1.95,twist(-25))
    guard dropped.began.count==1,dropped.ended==["motion dropped"],brief.ended==["turned back"] else{
        throw LessonError.message("A drop over 0.2 s must stop a scroll, and a shorter one must not.")
    }
    var tapped=run(1.6,twist(-25)).scroll
    guard tapped.scrolling,tapped.stop("tap")==[.ended("tap")],!tapped.scrolling,tapped.velocity==0,tapped.stop("tap").isEmpty else{
        throw LessonError.message("Stopping must end a scroll once, and nothing when there's none.")
    }
    let away=run(5){t in (-25*(ease((t-1)/0.3)-ease((t-3)/0.3)),SIMD2(0,25*ease((t-2)/0.3)))}
    guard away.began.count==1,away.ended==["aimed away"] else{throw LessonError.message("Aiming away must stop a scroll, and turning back after it must not start one.")}
    // A twist 19° off the case's axis aims along with it, more the further it turns, which isn't aiming away; aiming on top is.
    func diagonal(_ t:Double)->Double{-30*ease((t-1)/0.3)-30*ease((t-1.8)/0.4)+60*ease((t-3)/0.4)}
    let wider=run(5){t in (diagonal(t),SIMD2(0.35*diagonal(t),0))},aside=run(5){t in (diagonal(t),SIMD2(0.35*diagonal(t),25*ease((t-2.4)/0.3)))}
    guard wider.began.count==1,wider.ended==["turned back"],aside.began.count==1,aside.ended==["aimed away"] else{
        throw LessonError.message("A twist a little off the case's axis must keep scrolling as it turns further, until it's turned back or aimed away.")
    }
    let interrupted=run(4,allowed:{$0<1.8},twist(-25))
    guard run(4,allowed:{_ in false},twist(-25)).events.isEmpty,interrupted.began.count==1,interrupted.ended==["stopped"] else{
        throw LessonError.message("A scroll must not start, or go on, while it isn't allowed.")
    }
    // Stopped by a tap while twisted, a twist further soon after is the same hand, not a new scroll.
    let further=run(4,allowed:{!(1.6...1.65).contains($0)}){t in (twist(-25,back:9)(t).0-20*ease((t-1.9)/0.3),.zero)}
    guard further.began.count==1,further.ended==["stopped"] else{throw LessonError.message("A twist further right after a stopped scroll must not start another.")}
    guard run(4,onScreen:false,twist(-25)).events.isEmpty else{throw LessonError.message("A twist aimed off the screen must not scroll.")}
    guard run(4,{t in (90-110*ease((t-1.5)/0.8),.zero)}).events.isEmpty else{throw LessonError.message("Picking the case up off its side must not scroll.")}
    guard run(4,tremor:{$0<1 ? 0:0.3},twist(-25)).events.isEmpty,run(4,tremor:{$0<0.5 ? 0:0.3},twist(-25)).began.count==1 else{
        throw LessonError.message("A twist straight from lying still must not scroll, and one after the hand has held it a moment must.")
    }
    // A new way of holding the case becomes the usual one, and twisting back to the old one is going back until stayMemory after.
    let regripped=run(12.9){t in (-14*ease((t-1)/0.5),.zero)}
    let soon=run(16){t in (-14*ease((t-1)/0.5)+20*ease((t-13)/0.3),.zero)},later=run(21){t in (-14*ease((t-1)/0.5)+20*ease((t-18)/0.3),.zero)}
    guard abs(regripped.scroll.neutral+14)<3,soon.events.isEmpty,later.began.count==1 else{
        throw LessonError.message("A new way of holding the case must become the usual one, and the old one where the hand was for a while.")
    }
    // Held a little past neutralBand, a twist back toward the old hold and back again must leave nothing scrolling; one past
    // the old hold scrolls, and turning it back stops it.
    for grip in [16.0,17.0]{
        let toward=run(20){t in (grip*ease((t-1)/0.5)-20*(ease((t-8)/0.3)-ease((t-8.7)/0.3)),.zero)}
        let past=run(20){t in (grip*ease((t-1)/0.5)-(grip+14)*(ease((t-8)/0.3)-ease((t-10)/0.3)),.zero)}
        guard toward.events.isEmpty,!toward.scroll.scrolling,past.began.count==1,past.ended==["turned back"] else{
            throw LessonError.message("Held \(grip)° off, twisting toward the old hold and back must not leave a scroll running.")
        }
    }
    // Stopped by a tap and held there, a twist further later is a new scroll, and going back to how the case was held before
    // the first one stops it, however fast that turns through where the second one started.
    let resumed=run(9,allowed:{!(1.6...1.65).contains($0)}){t in (-25*ease((t-1)/0.3)-20*ease((t-3)/0.3)+45*ease((t-5)/0.3),.zero)}
    guard resumed.began.count==2,resumed.ended==["stopped","back where the hand was"],!resumed.scroll.scrolling else{
        throw LessonError.message("A scroll started from a held twist must stop when the case goes back to how it was held before.")
    }
    // The same, with a hand that never stayed anywhere before the first scroll: only where that scroll started tells.
    let unsteady=run(9,allowed:{!(1.4...1.45).contains($0)}){t in (-25*ease((t-0.8)/0.3)-20*ease((t-3)/0.3)+45*ease((t-5)/0.3),.zero)}
    guard unsteady.began.count==2,unsteady.ended==["stopped","back where the hand was"],!unsteady.scroll.scrolling else{
        throw LessonError.message("Going back to where a stopped scroll had started must stop a scroll from the stopped twist.")
    }
    // Stopped by a tap and kept there 20 s, a twist further and back to the old hold still stops.
    let kept=run(32,allowed:{!(1.6...1.65).contains($0)}){t in (-25*ease((t-1)/0.3)-20*ease((t-22)/0.3)+45*ease((t-24)/0.3),.zero)}
    guard kept.began.count==2,kept.ended.first=="stopped",!kept.scroll.scrolling else{
        throw LessonError.message("After a tap-stopped twist kept a while, going back to the old hold must stop the next scroll.")
    }
    // Stopped by a tap, or by aiming away, and turned back, the same twist again is a new scroll.
    let again=run(12,allowed:{!(1.6...1.65).contains($0)}){t in (-25*(ease((t-1)/0.3)-ease((t-3.1)/0.4)+ease((t-7)/0.3)-ease((t-9)/0.3)),.zero)}
    let aimedAgain=run(12){t in (-25*(ease((t-1)/0.3)-ease((t-3.1)/0.4)+ease((t-7)/0.3)-ease((t-9)/0.3)),SIMD2(25*(ease((t-1.6)/0.3)-ease((t-3.1)/0.5)),0))}
    guard again.began.count==2,again.ended==["stopped","turned back"],aimedAgain.began.count==2,aimedAgain.ended==["aimed away","turned back"] else{
        throw LessonError.message("After a stopped scroll and a turn back, the same twist must scroll again.")
    }
    // Two small steps away, each held, can't make the hand forget its usual hold; neither can twists that didn't scroll,
    // pumped and held on the way.
    let steps=run(30){t in (-15*ease((t-20)/0.5)-17*ease((t-21.5)/0.5)+32*ease((t-24.75)/0.3),.zero)}
    let pumped=run(37.4){t in (16*ease((t-20)/0.5)-24*ease((t-23)/0.3)+11*ease((t-24.7)/0.4)-11*ease((t-26.3)/0.3)+24*ease((t-28)/0.3),.zero)}
    guard steps.events.isEmpty,!steps.scroll.scrolling,!pumped.scroll.scrolling else{
        throw LessonError.message("Going back to the usual hold after small steps or refused twists must not leave a scroll running.")
    }
    // A new hold reached without scrolling, with the aim swinging, becomes the usual one: once the old one is a while ago,
    // a twist toward it scrolls.
    let swung=run(30){t in (22*ease((t-1)/0.4)-25*(ease((t-20)/0.3)-ease((t-22)/0.3)),SIMD2(12*sin(.pi*min(1,max(0,(t-1)/0.4))),0))}
    guard swung.began.count==1,swung.ended==["turned back"] else{throw LessonError.message("A hold reached without scrolling must become the usual one.")}
    // Small steps that each stay within stopWithin of the last can't walk the usual hold away either.
    let walked=run(36){t in (9*(ease((t-20)/0.4)+ease((t-21.6)/0.4)+ease((t-23.2)/0.4))-27*ease((t-30.7)/0.3),.zero)}
    guard !walked.scroll.scrolling else{throw LessonError.message("Small steps away must not make the hand forget its usual hold.")}
    // Re-gripped a moment ago, a twist toward the old hold that doesn't scroll leaves the new one as where to come back to.
    let fresh=run(14){t in (16*ease((t-1)/0.5)-25*(ease((t-2)/0.3)-ease((t-2.7)/0.3)),.zero)}
    guard !fresh.scroll.scrolling else{throw LessonError.message("Coming back from a twist that didn't scroll must not start one.")}
    // After a tap-stopped scroll was continued and turned back, the usual twist scrolls again.
    let resumedAgain=run(16,allowed:{!(1.6...1.65).contains($0)}){t in (-25*ease((t-1)/0.3)-20*ease((t-3)/0.3)+45*ease((t-5)/0.3)-25*(ease((t-12)/0.3)-ease((t-13.5)/0.3)),.zero)}
    guard resumedAgain.began.count==3,resumedAgain.ended.last=="turned back" else{
        throw LessonError.message("After a resumed scroll is turned back, the usual twist must scroll again.")
    }
    // A scroll that stopped away from where it started, back where the hand was, doesn't start again by going to its start.
    let awayEnd=run(30){t in (-14*ease((t-20)/0.4)+32*ease((t-21)/0.3)-10*ease((t-23)/0.3)-22*ease((t-25)/0.3),.zero)}
    guard awayEnd.began.count==1,awayEnd.ended==["back where the hand was"],!awayEnd.scroll.scrolling else{
        throw LessonError.message("Going back to where a scroll had started after it stopped away from there must not scroll.")
    }
    // Started off how the case usually sits and eased back toward it, a scroll slows down well before it would stop there.
    let eased=run(8){t in (12*ease((t-0.5)/0.3)-28*ease((t-1.2)/0.3)+2*ease((t-2.2)/0.4)+26*ease((t-4.5)/0.3),.zero)}
    let slowed=eased.speeds.filter{$0.t>3.5 && $0.t<4.4}
    guard eased.began.count==1,eased.ended==["turned back"],!slowed.isEmpty,slowed.allSatisfy({$0.v<0 && -$0.v<=Scroll.taper*Scroll.speed(16)}) else{
        throw LessonError.message("Easing a scroll back toward how the case sits must slow it down before it stops.")
    }
    // A twist landing just outside where the hand was is refused cleanly, not started and stopped at once.
    let edgeOfOld=run(12){t in (14*ease((t-1)/0.5)-24*(ease((t-8)/0.3)-ease((t-9.5)/0.3)),.zero)}
    guard edgeOfOld.events.isEmpty else{throw LessonError.message("A twist ending at the edge of where the hand was must not flicker into a scroll.")}
    // Turned through its start toward how the case usually sits, a scroll from a twisted hold stops short of scrolling back.
    let throughHome=run(8){t in (-15*ease((t-0.4)/0.3)-25*ease((t-0.9)/0.3)+51*ease((t-2.5)/0.4),.zero)}
    guard throughHome.began.count==1,throughHome.ended==["back to how the case usually sits"],!throughHome.scroll.scrolling else{
        throw LessonError.message("Turning a scroll back through its start toward how the case sits must stop it.")
    }
    // A slower turn through to the other side still reverses as one scroll.
    let slowThrough=run(7){t in (-25*ease((t-1)/0.3)+50*ease((t-2)/1.2)-25*ease((t-4)/0.3),.zero)}
    guard slowThrough.began.count==1,slowThrough.ended==["turned back"],slowThrough.speeds.contains(where:{$0.v<0}),slowThrough.speeds.contains(where:{$0.v>0}) else{
        throw LessonError.message("Turning through to the other side over a second must reverse the scroll, not stop it.")
    }
    // Turned back only until the page looks still, it is stopped.
    let partway=run(5){t in (-25*ease((t-1)/0.3)+16*ease((t-2.3)/0.3),.zero)},edge=run(5){t in (-25*ease((t-1)/0.3)+15*ease((t-2.3)/0.3),.zero)}
    guard partway.began.count==1,partway.ended==["turned back"],partway.scroll.velocity==0,edge.ended==["turned back"],edge.scroll.velocity==0 else{
        throw LessonError.message("Turning back to where the page looks still must stop the scroll.")
    }
    // Where the case lay on a table isn't how the hand holds it: picked up, a twist scrolls and turning it back stops it.
    let desk=run(26,tremor:{$0<20 ? 0:0.3}){t in (40-40*ease((t-20)/0.8)+20*(ease((t-23)/0.3)-ease((t-23.7)/0.3)),.zero)}
    guard desk.began.count==1,desk.ended==["turned back"] else{throw LessonError.message("Where the case lay must not count as how it's held.")}
    let fast=run(4,twist(-45,over:0.2)),rises=zip(fast.speeds,fast.speeds.dropFirst()).map{abs($1.v)-abs($0.v)}
    guard fast.began.count==1,rises.allSatisfy({$0<=80.001}),fast.speeds.map({abs($0.v)}).max()==Scroll.fastest else{
        throw LessonError.message("A big twist must build up to the fastest scroll, not jump to it.")
    }
    guard Scroll.speed(8)==0,Scroll.speed(18)==250,Scroll.speed(-25)==722.5,Scroll.speed(60)==Scroll.fastest,Scroll.turn(350)==(-10) else{
        throw LessonError.message("Scroll speed or twist arithmetic changed.")
    }
    // The click check: a tap's own turn clicks once the wait is over; a twist is dropped as soon as it shows.
    func click(_ since:Double)->ClosedCaseClickCheck.Click{.init(point:CGPoint(x:0.3,y:0.4),since:since,jolt:0.3,repeated:false)}
    var check=ClosedCaseClickCheck()
    for t in stride(from:9.5,to:10.0,by:0.01){_=check.twist(1,at:t)}
    guard check.tap(click(10),latest:10.02).isEmpty,check.waiting,check.twist(3.5,at:10.03).isEmpty,check.twist(4,at:10.11)==[.click(click(10),turned:3)],
          !check.waiting else{throw LessonError.message("A tap that turns the case a little must click once the wait is over.")}
    guard check.tap(click(12),latest:12.01).isEmpty,check.twist(-1,at:12.02).isEmpty,check.twist(-4,at:12.03)==[.drop(click(12),turned:8)] else{
        throw LessonError.message("A tap whose case goes on turning must not click.")
    }
    guard check.tap(click(14),latest:14.01).isEmpty,check.twist(-3,at:14.02).isEmpty,check.tap(click(14.2),latest:14.21)==[.click(click(14),turned:1)],check.waiting else{
        throw LessonError.message("Another tap must decide one still waiting.")
    }
    check.reset()
    guard !check.waiting,check.twist(30,at:15).isEmpty else{throw LessonError.message("A reset must forget a waiting click.")}
    // A tap whose aim goes on 4.5° is a flick setting off, and is dropped as soon as it shows; a tap's own small aim clicks.
    for t in stride(from:15.5,to:16.0,by:0.01){_=check.twist(1,aim:SIMD2(2,1),at:t)}
    guard check.tap(click(16),latest:16.01).isEmpty,check.twist(1,aim:SIMD2(3,1),at:16.02).isEmpty,check.twist(1,aim:SIMD2(7,1),at:16.04)==[.aimed(click(16),moved:5)] else{
        throw LessonError.message("A tap whose aim goes on 4.5° or more must not click: it's a flick setting off.")
    }
    guard check.tap(click(17),latest:17.01).isEmpty,check.twist(1,aim:SIMD2(7.5,1),at:17.02).isEmpty,check.twist(1,aim:SIMD2(8,1),at:17.11)==[.click(click(17),turned:0)] else{
        throw LessonError.message("A tap that moves the aim a little must click once the wait is over.")
    }
    // After a gap in the reads, the aim is measured from the first read after the tap, not from where it was before the gap.
    guard check.tap(click(19),latest:19.01).isEmpty,check.twist(1,aim:SIMD2(13,1),at:19.02).isEmpty,check.twist(1,aim:SIMD2(13.2,1),at:19.11)==[.click(click(19),turned:0)] else{
        throw LessonError.message("A tap after a gap in the reads must measure the aim from after the gap.")
    }
    var detail="synthetic twists both ways, off its axis, slow, small, through, partway back, aiming, aimed off, picked up, off a table, re-gripped, resumed, retried, stepped and pumped, at 50 to 200 Hz in batches, drops, stops, speed, and the click check for twists and flicks"
    if let fixtures {
        // The recorded motion through the real orientation code, with the grip saved on the Mac this was tuned on, and with that
        // grip turned 10° each way about its right and up axes and 15° about up, since another hold points another way. The
        // offset is like the recorded AirPods', and the pose the fusion starts from is the center.
        let segments=try loadClosedCaseTapFixtures(fixtures)
        let context=try makeClosedCaseMotionContext()
        context.evaluateScript("""
        var replayGrip={right:[0.3569,-0.1828,0.0889],up:[0.0134,-0.2423,-0.1655],gravity:[0.7632,-0.4394,0.4738]},replayBias=[0.3,0.7,-0.15];
        function replayTurned(axis,degrees){const a=degrees*Math.PI/360,q=[Math.cos(a),...unit(replayGrip[axis]).map(x=>x*Math.sin(a))];
         return new Grip({right:rotate(q,replayGrip.right),up:rotate(q,replayGrip.up),gravity:replayGrip.gravity});}
        // The fusion runs row by row whatever the batches, so it runs once per segment. Each batch then does what the session
        // does: the newest gyroscope stamp, and the twist once the fusion is ready, with the pose it was first ready in as the center.
        var replayed=[];
        function replayFusion(rows){rawFusion=new Orientation({bias:replayBias});
         replayed=rows.map(row=>{rawFusion.feed(row);const stamp=(rawFusion.last[12]||{}).stamp;
          return rawFusion.ready?{stamp,q:rawFusion.q.slice(),gravity:rawFusion.referenceGravity.slice()}:{stamp};});}
        function replayBatches(grip,sizes){const out=[];
         for(let i=0,k=0;i<replayed.length;k++){const end=Math.min(replayed.length,i+sizes[k%sizes.length]),now=replayed[end-1];i=end;
          if(now.q&&!grip.center)grip.recenter(now.q,now.gravity,true);
          out.push([end,now.stamp,now.q?grip.twist(now.q):null]);}
         return out;}
        """)
        // Batches as the session reads them: a few rows at 200 Hz, of each size from 2 to 8 and shuffled, and 1 to 3 rows at 50 Hz.
        var seed:UInt64=1
        let shuffled=(0..<5000).map{_ in seed=seed&*6364136223846793005&+1442695040888963407;return 2+Int(seed>>33)%7}
        let grips=["new Grip(replayGrip)","replayTurned('right',10)","replayTurned('right',-10)","replayTurned('up',10)","replayTurned('up',-10)",
                   "replayTurned('up',15)","replayTurned('up',-15)"]
        var scrolled:[String]=[],clicked:[Int]=[],replays=0
        for segment in segments{
            context.objectForKeyedSubscript("replayFusion")?.call(withArguments:[segment.rows])
            let seconds=((segment.rows.last?[2] ?? 0)-(segment.rows.first?[2] ?? 0))*1e-6
            for grip in grips{
                for sizes in Double(segment.rows.count)/max(seconds,1e-3)>200 ? [[2],[3],[5],[8],shuffled]:[[1],[2],[3]]{
                    guard let batches=context.objectForKeyedSubscript("replayBatches")?.call(withArguments:[context.evaluateScript(grip) as Any,sizes])?.toArray() as? [[Any]],
                          context.exception==nil else{throw LessonError.message("The recorded motion didn't replay: \(context.exception?.toString() ?? "").")}
                    var taps=ClosedCaseTapDetector(),scroll=Scroll(),check=ClosedCaseClickCheck(),decisions:[ClosedCaseClickCheck.Decision]=[],start=0
                    let name="\(segment.name) (\(grip), \(sizes.count>1 ? "shuffled":"\(sizes[0])-row") batches)"
                    for batch in batches{
                        guard let end=(batch.first as? NSNumber)?.intValue else{continue}
                        let rows=Array(segment.rows[start..<end]);start=end
                        for case .tap(let since,let jolt,let repeated) in taps.feed(rows){
                            decisions+=check.tap(.init(point:.zero,since:since,jolt:jolt,repeated:repeated),latest:(rows.map{$0[2]}.max() ?? 0)*1e-6)
                        }
                        guard batch.count==3,let stamp=batch[1] as? Double,let twist=batch[2] as? [Double],twist.count==5 else{continue}
                        decisions+=check.twist(twist[0],aim:SIMD2(twist[1],twist[2]),at:stamp*1e-6)
                        let events=scroll.feed(at:stamp*1e-6,twist:twist[0],aim:SIMD2(twist[1],twist[2]),onScreen:abs(twist[3])<=1.1 && abs(twist[4])<=1.1,point:.zero,allowed:!check.waiting)
                        if segment.name != "lidclose",events.contains(where:{if case .began=$0{return true};return false}){scrolled.append(name)}
                    }
                    let clicks=decisions.filter{if case .click=$0{return true};return false}.count
                    let drops=decisions.compactMap{decision->Double? in switch decision{case .drop(let tap,_),.aimed(let tap,_):return tap.since-1e3;case .click:return nil}}
                    // As in the tap check, the last of the 15 hand-held taps is followed at once by movement and may be missed.
                    if segment.name=="held"{
                        guard (14...15).contains(clicks) else{throw LessonError.message("\(clicks) of 15 recorded hand-held taps clicked with the click check in \(name); at least 14 must.")}
                        clicked.append(clicks)
                    }
                    // Turning the case upright after closing the lid jolts it like a tap at 5.78 s, and the check must catch that.
                    if segment.name=="lidclose",!drops.contains(where:{abs($0-5.78)<0.05}){
                        throw LessonError.message("The twist that jolts like a tap while the lid closes wasn't caught in \(name): dropped at \(drops).")
                    }
                    replays+=1
                }
            }
        }
        // The lid closing ends with the case turned upright, a twist; pointing only starts after it.
        guard scrolled.isEmpty else{throw LessonError.message("Recorded pointing or handling scrolled: \(scrolled.joined(separator:", ")).")}
        detail+="; recorded, with the saved grip and turned four ways by 10° and two by 15°, in \(replays) batchings: \(clicked.min() ?? 0) to \(clicked.max() ?? 0) of 15 hand-held taps clicked, the lid's twist jolt dropped, no scroll in \(segments.filter{$0.name != "lidclose"}.count) pointing and handling segments"
    }
    print("PASS: closed-case twist to scroll, \(detail)")
}
