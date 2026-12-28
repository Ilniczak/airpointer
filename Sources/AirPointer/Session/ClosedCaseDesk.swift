import Foundation

// Desk mode: the closed case lies flat on a desk and slides like a mouse. There is no optical sensor, so a slide comes from
// the accelerometer: the reading less gravity, integrated twice. That drifts, so each slide counts from a standstill and ends
// at the next one: a still case has stopped, and so has a slide that turns to run backward as it slows. Gravity is the reading
// at rest, turned with the gyroscope while the case moves, so a case rocking on its round back doesn't slide. Forward is
// learned from one slide away from the person; right follows from it and from which way turning right turns this sensor,
// which the saved grip says. Lifting the front or back scrolls, tipping the case onto a side switches spaces, and a case lifted
// off the desk moves nothing until it lies still again, so it can be set down elsewhere, as with a mouse.
// Readings are in g in the sensor's own sense, rotation in degrees a second, times in sensor seconds, distances in metres.
struct ClosedCaseDesk {
    // laid: the case lies flat, so the desk is known. learned: forward came from a slide. refused: a slide that couldn't teach
    // forward, and why. space: switch one space left (−1) or right (+1).
    enum Event:Equatable{case laid,learned,refused(String),scrollBegan,scrollEnded,space(Int)}
    static let standardGravity=9.80665
    // Calm: within stillAccel of gravity and turning under stillRotation. Still: calm for stillFor, over three readings or more.
    static let stillFor=0.05,stillAccel=0.012,stillRotation=4.0
    // Lying on the desk: calm, with the rotation within lieRotation of its own average, for lieFor, which a hand holding the
    // case up doesn't manage (Tests/TapFixtures.csv: 0.5–0.8°/s of tremor in the hand, 0.1–0.2°/s on a table).
    static let lieFor=0.3,lieRotation=1.5
    // How the case lies follows it within flatTrack. Lying relay or more away for relayFor, it was laid down another way; so
    // was a case picked up and set down further than flatTrack from how it lay, once it lies there for relayHandled (a closed
    // case rests on its rounded back at whatever angle it was set down, 17° off in a recorded session).
    static let flatTrack=8.0,relay=40.0,relayFor=1.0,relayHandled=0.4
    // A slide starts past startAccel along the desk. Still and slower than stopSpeed, or still for longStill, it has stopped;
    // so has one running backward under endShare of its peak speed. Pushed less than quietShare of its strongest push (and
    // under quietFloor) for quietFor, and down to endShare of its peak speed, it eases out over endEase: the last moment of a
    // slide, which the reading barely shows. A slow slide pushes gently all along, so the share keeps its end from easing out.
    static let startAccel=0.012,stopSpeed=0.02,longStill=0.3,quietShare=0.12,quietFloor=0.006,quietFor=0.025,endShare=0.35,endEase=0.04
    // Lifted: tilted past slideTilt, or moving up or down by more than liftImpulse (g·s over liftWindow) for liftHold. A tap
    // pushes the case down and the desk pushes it back within a few hundredths of a second, so even a firm one isn't a lift.
    // A tap needs liftQuiet since the last lift before it.
    static let slideTilt=6.0,liftImpulse=0.004,liftWindow=0.15,liftHold=0.04,liftQuiet=0.3
    // Tilted past holdTilt, a slide's points wait: a case that rocks back flat gets them, one that goes on to be lifted or
    // tilted for a scroll or a space doesn't. After holdFor they go through anyway, so a case resting a little tilted still moves.
    static let holdTilt=3.0,holdFor=0.25
    // Points per metre when slow, growing with speed up to speedCap, so a quick slide goes further, as with a mouse.
    static let pointsPerMetre=5000.0,speedReference=0.12,speedCap=0.5
    // Forward comes from a slide at least learnDistance long that strays at most learnStraight of that from its line. Shorter
    // than mention, it is only logged.
    static let learnDistance=0.03,learnStraight=0.35,mention=0.01
    // Scroll: lift the front or back scrollStart, mostly (dominance) about that axis, for scrollEngage, having lain on the desk
    // within fromDesk. gain·(tilt−scrollZero)² points a second up to fastest, rising by at most scrollRise a second. Back
    // under scrollZero for scrollRelease stops it.
    static let scrollStart=10.0,scrollZero=5.0,dominance=1.5,scrollEngage=0.12,scrollRelease=0.1,scrollGain=2.0,fastest=3000.0,scrollRise=8000.0
    // Spaces: tip the case onto a side spaceAngle, mostly about that axis, for spaceEngage. The next needs it back under spaceRearm.
    static let spaceAngle=25.0,spaceEngage=0.1,spaceRearm=10.0,fromDesk=1.5
    // A tilt is held when the case turns under steadyRotation for the whole engage time. Picking the case up turns it faster
    // than handleRotation, jolts it more than handleJolt or tips it past handleTilt (Tests/TapFixtures.csv, lidclose: 100–700°/s
    // and 0.15–0.2 g as it's picked up off the table): that ends a scroll, and nothing tilts again until it lies on the desk.
    static let steadyRotation=60.0,handleRotation=250.0,handleJolt=0.15,handleTilt=50.0
    static let maximumGap=0.25,settleGravity=1.0,rampFor=0.15
    // Past leakAfter a slide's speed leaks away over leakFor (a recorded hand resting on the case carried the pointer on at
    // 5 cm/s for 3.7 s); a real slide is mostly over by then.
    static let leakAfter=0.6,leakFor=0.3,gravityLeak=0.4

    private struct Slide{
        var from:Double,velocity=SIMD3<Double>.zero,acceleration:SIMD3<Double>,distance=SIMD3<Double>.zero
        var peak=0.0,strongest=0.0,heading=SIMD3<Double>.zero,quietSince:Double?,points=0.0,path:[SIMD3<Double>]=[]
    }
    // The gyroscope's resting offset, kept current by the orientation code.
    var bias=SIMD3<Double>.zero
    // +1 when turning the case right turns its sensor about the way gravity reads, −1 the other way.
    let handedness:Double
    // Gravity's reading when the case lies flat, and the reading's change for a push away from the person, along the desk.
    private(set) var flat:SIMD3<Double>?,forward:SIMD3<Double>?
    private var savedFlat:SIMD3<Double>?,savedForward:SIMD3<Double>?
    // Forward as the room keeps it, turned with the case by the gyroscope since it last lay on the desk: a case picked up and
    // set down turned still slides away from the person the same way.
    private var carried:SIMD3<Double>?
    private var gravity:SIMD3<Double>?,rotation:(t:Double,w:SIMD3<Double>)?,last:(t:Double,across:SIMD3<Double>)?
    private var calmSince:Double?,calmCount=0,lyingSince:Double?,lyingMean=SIMD3<Double>.zero,lyingCount=0,lastLying = -Double.infinity
    private var runs:[(from:Double,to:Double)]=[]
    private var vertical:[(t:Double,v:Double)]=[],rising:Double?,liftFrom:Double?,lifts:[(from:Double,to:Double)]=[]
    private var settling=true,heldUntil = -Double.infinity
    private var slide:Slide?,ramp:[(t:Double,across:SIMD3<Double>)]=[]
    private var waiting=SIMD2<Double>.zero,waitingSince:Double?,waited=false
    private(set) var scrolling=false,scrollVelocity=0.0,pitch=0.0,roll=0.0
    private var scrollFrom:Double?,scrollBelow:Double?,spaceFrom:Double?,spaceLatched=false,steadySince:Double?,handledAt = -Double.infinity
    // Points to move the pointer, right and down, since the session last took them.
    private(set) var moved=SIMD2<Double>.zero
    // What happened, for the session log. The reader empties it.
    var notes:[String]=[]
    // Each reading along the desk while set, for the desk setup: the push less gravity, how fast the case turns (°/s), how far
    // it tilts from lying flat (°), and whether it lies on the desk. The reader empties it.
    var trace:[(t:Double,across:SIMD3<Double>,turning:Double,tilt:Double,lying:Bool)]?

    init(flat:SIMD3<Double>?=nil,forward:SIMD3<Double>?=nil,handedness:Double=1){
        savedFlat=flat.flatMap{Self.unit($0)};savedForward=forward.flatMap{Self.unit($0)};self.handedness=handedness<0 ? -1:1
    }
    var ready:Bool{flat != nil}
    var learning:Bool{flat != nil && forward==nil}
    var sliding:Bool{slide != nil}
    // Forward and right along the desk, in the reading's sense.
    var axes:(forward:SIMD3<Double>,right:SIMD3<Double>)?{
        guard let flat,let forward,let right=Self.unit(Self.cross(flat,forward)*handedness) else{return nil}
        return (forward,right)
    }
    var saved:[String:Any]?{
        guard let flat,let forward else{return nil}
        return ["flat":[flat.x,flat.y,flat.z],"forward":[forward.x,forward.y,forward.z],"handedness":handedness]
    }
    mutating func takeMoved()->SIMD2<Double>{defer{moved = .zero};return moved}
    // A tap holds the pointer: nothing moves until `t`, and a slide under way is over.
    mutating func hold(until t:Double){heldUntil=max(heldUntil,t);slide=nil;moved = .zero}
    mutating func forgetForward(){
        forward=nil;savedForward=nil;slide=nil;moved = .zero;settling=true
        notes.append("forgot forward: slide the case away from you once to set it again")
    }
    // Whether the case lay still on the desk through `span` before `t`, and hadn't been lifted for a while before that. Only
    // what happened before `t` counts, so a tap's own jolt can't turn it down.
    func restedBefore(_ t:Double,for span:Double)->Bool{
        let quiet=t-span-Self.liftQuiet
        guard flat != nil,liftFrom.map({$0>=t}) ?? true,!lifts.contains(where:{$0.to>=quiet && $0.from<t}) else{return false}
        return (runs+(calmSince.map{[(from:$0,to:Double.infinity)]} ?? [])).contains{$0.from<=t-span && $0.to>=t-0.02}
    }

    // Motion rows as the helper writes them: sequence, service (11 accelerometer, 12 gyroscope), sensor microseconds, host
    // uptime, then x, y, z in units of 1e-5. A batch can arrive out of order across services.
    mutating func feed(_ rows:[[Double]])->[Event]{
        rows.filter{$0.count==7}.sorted{$0[2]<$1[2]}.flatMap{feed(service:Int($0[1]),stamp:$0[2],x:$0[4],y:$0[5],z:$0[6])}
    }
    mutating func feed(service:Int,stamp:Double,x:Double,y:Double,z:Double)->[Event]{
        let t=stamp*1e-6,v=SIMD3(x,y,z)*1e-5
        guard t.isFinite,v.x.isFinite,v.y.isFinite,v.z.isFinite else{return []}
        if service==12{rotation=(t:t,w:v);return []}
        guard service==11 else{return []}
        if let last,t<=last.t{return []}
        return step(t,v)
    }
    private mutating func step(_ t:Double,_ a:SIMD3<Double>)->[Event]{
        let w=rotation.map{abs($0.t-t)<=Self.maximumGap ? $0.w-bias:.zero} ?? .zero
        guard let previous=last,t-previous.t<=Self.maximumGap,var g=gravity else{
            // A first reading, or the first after a long drop: start over from it, as if the case had just been set down.
            var events:[Event]=[]
            if let slide{events=end(slide,at:t,why:"motion dropped")}
            gravity=a;last=(t:t,across:.zero);calmSince=nil;calmCount=0;lyingSince=nil;vertical=[];rising=nil;slide=nil;settling=true
            return events
        }
        let dt=t-previous.t
        var events:[Event]=[]
        // Gravity turns the other way to the case; its size stays what it read at rest.
        let size=Self.length(g)
        g+=Self.cross(g,w*(Double.pi/180))*dt;g*=size/max(Self.length(g),1e-9)
        let calm=Self.length(a-g)<=Self.stillAccel && Self.length(w)<=Self.stillRotation
        if calm{if calmSince==nil{calmSince=t;calmCount=0};calmCount+=1}
        else if let since=calmSince{runs.append((from:since,to:previous.t));calmSince=nil}
        runs.removeAll{t-$0.to>2}
        let calmFor=calmSince.map{t-$0} ?? 0,still=calmFor>=Self.stillFor && calmCount>=3
        if !calm{lyingSince=nil}
        else if lyingSince != nil,Self.length(w-lyingMean)<=Self.lieRotation{lyingCount+=1;lyingMean+=(w-lyingMean)/Double(lyingCount)}
        else{lyingSince=t;lyingMean=w;lyingCount=1}
        // At rest gravity is the reading: its size at once, its direction averaged over how long the case has been calm, up to
        // settleGravity, so a slow push building up on a still case isn't taken for gravity before it shows. Away from a slide
        // it eases toward the reading, which is then mostly gravity, so a tilt held in the hand doesn't drift. During a slide it
        // only turns, or the push would leak into it.
        if slide==nil{
            let off=a-g,along=g*(Self.dot(off,g)/max(Self.dot(g,g),1e-12))
            if still{g+=along*min(1,dt/0.05)+(off-along)*min(1,dt/max(0.2,min(Self.settleGravity,calmFor)))}
            else if abs(Self.length(a)-size)<0.05{g+=off*min(1,dt/0.25);g*=size/max(Self.length(g),1e-9)}
        }else if let s=slide,t-s.from>Self.leakAfter,abs(Self.length(a)-size)<0.05{
            // A slide past leakAfter: what the gyroscope's offset turned gravity wrong by eases back over gravityLeak, so its
            // error stops pushing the slide on.
            g+=(a-g)*min(1,dt/Self.gravityLeak);g*=size/max(Self.length(g),1e-9)
        }
        gravity=g
        let down=g/max(Self.length(g),1e-9)
        if !(lyingSince.map{t-$0>=Self.lieFor} ?? false),let forward{
            var c=carried ?? forward;c+=Self.cross(c,w*(Double.pi/180))*dt;carried=Self.unit(c)
        }
        // Tilts start from lying flat on the desk: a hand can hold the case as still as a desk, but not flat on it.
        if let since=lyingSince,t-since>=Self.lieFor{
            events+=lie(t,down,since:since)
            if let flat,Self.degrees(down,flat)<=Self.slideTilt{lastLying=t}
        }
        let change=a-g,up=Self.dot(change,down),across=change-down*up
        vertical.append((t:t,v:up));while let first=vertical.first,t-first.t>Self.liftWindow{vertical.removeFirst()}
        var impulse=0.0
        for (x,y) in zip(vertical,vertical.dropFirst()){impulse+=(x.v+y.v)*0.5*(y.t-x.t)}
        if abs(impulse)>Self.liftImpulse{rising=rising ?? t}else{rising=nil}
        let tilt=flat.map{Self.degrees(down,$0)} ?? 0
        if trace != nil{trace!.append((t:t,across:change-down*up,turning:Self.length(w),tilt:tilt,lying:lyingSince.map{t-$0>=Self.lieFor} ?? false))}
        let lifted=tilt>Self.slideTilt || rising.map{t-$0>=Self.liftHold} ?? false
        if lifted{liftFrom=liftFrom ?? t}else if let from=liftFrom{lifts.append((from:from,to:previous.t));liftFrom=nil}
        lifts.removeAll{t-$0.to>3}
        events+=tilts(t,down,dt:dt,turning:Self.length(w),jolt:abs(Self.length(a)-size))
        if flat==nil || lifted || scrolling || spaceLatched || t<heldUntil{
            if let slide{events+=end(slide,at:t,why:lifted ? "lifted":scrolling ? "scrolling":spaceLatched ? "tipped to a side":"held for a tap")}
            slide=nil;waiting = .zero;waitingSince=nil
            // Lifted or tilted, it slides again only once it lies on the desk: a hand holding it still in the air doesn't count.
            if t>=heldUntil{settling=true}
        }else if settling{
            if let since=lyingSince,t-since>=Self.lieFor{settling=false}
        }else{
            if slide==nil,Self.length(across)>Self.startAccel{slide=begin(t,across)}
            if var s=slide{
                let acceleration=across*Self.standardGravity,before=s.velocity
                s.velocity+=(acceleration+s.acceleration)*0.5*dt;s.acceleration=acceleration
                // A slide that goes on past leakAfter loses speed over leakFor: a hand resting on the case keeps it from ever
                // lying still, and a hundredth of a g of error in gravity would otherwise carry the pointer on by itself.
                if t-s.from>Self.leakAfter{s.velocity*=exp(-dt/Self.leakFor)}
                var speed=Self.length(s.velocity)
                s.peak=max(s.peak,speed)
                if speed>=Self.endShare*s.peak,speed>0{s.heading=s.velocity/speed}
                s.strongest=max(s.strongest,Self.length(across))
                if Self.length(across)<max(Self.quietFloor,Self.quietShare*s.strongest){s.quietSince=s.quietSince ?? t}else{s.quietSince=nil}
                if let quiet=s.quietSince,t-quiet>=Self.quietFor,speed<Self.endShare*s.peak{s.velocity*=exp(-dt/Self.endEase);speed=Self.length(s.velocity)}
                s.distance+=(before+s.velocity)*0.5*dt
                if forward==nil{s.path.append(s.distance)}
                if let axes{
                    let was=SIMD2(Self.dot(before,axes.right),Self.dot(before,axes.forward)),now=SIMD2(Self.dot(s.velocity,axes.right),Self.dot(s.velocity,axes.forward))
                    let metres=(was+now)*0.5*dt,gain=Self.pointsPerMetre*(1+min(Self.length(now),Self.speedCap)/Self.speedReference)
                    let points=SIMD2(metres.x,-metres.y)*gain
                    s.points+=Self.length(metres)*gain
                    if tilt<=Self.holdTilt{waited=false}
                    if tilt>Self.holdTilt,!waited{
                        waiting+=points;let since=waitingSince ?? t;waitingSince=since
                        if t-since>=Self.holdFor{moved+=waiting;waiting = .zero;waitingSince=nil;waited=true}
                    }else{moved+=waiting+points;waiting = .zero;waitingSince=nil}
                }
                if still,speed<Self.stopSpeed || calmFor>=Self.longStill{events+=end(s,at:t,why:"stopped");slide=nil}
                else if s.peak>0.01,speed<Self.endShare*s.peak,Self.dot(s.velocity,s.heading)<0{events+=end(s,at:t,why:"ran backward");slide=nil}
                else{slide=s}
                // A slide that ended on the desk gets what was waiting.
                if slide==nil{moved+=waiting;waiting = .zero;waitingSince=nil}
            }
        }
        if slide==nil{ramp.append((t:t,across:across));while let first=ramp.first,t-first.t>Self.rampFor{ramp.removeFirst()}}else{ramp=[]}
        last=(t:t,across:across)
        return events
    }
    // A slide starts: the push grew out of the noise a little before it passed startAccel, so its speed counts from there,
    // back through readings pushing the same way more than quietFloor, up to rampFor.
    private func begin(_ t:Double,_ across:SIMD3<Double>)->Slide{
        let way=across/max(Self.length(across),1e-12)
        var from=ramp.count
        while from>0,Self.dot(ramp[from-1].across,way)>Self.quietFloor{from-=1}
        let grew=Array(ramp[from...])
        var s=Slide(from:grew.first?.t ?? last?.t ?? t,acceleration:(grew.last?.across ?? .zero)*Self.standardGravity)
        for (x,y) in zip(grew,grew.dropFirst()){
            let before=s.velocity;s.velocity+=(x.across+y.across)*(0.5*(y.t-x.t)*Self.standardGravity);s.distance+=(before+s.velocity)*0.5*(y.t-x.t)
        }
        s.peak=Self.length(s.velocity)
        return s
    }
    // A slide is over: log it, and while forward isn't known, learn it from the slide if it went far enough in a straight line.
    private mutating func end(_ s:Slide,at t:Double,why:String)->[Event]{
        let metres=Self.length(s.distance)
        notes.append(String(format:"slide %@ after %.0f ms: %.1f cm, peak %.2f m/s, %.2f m/s left over, %.0f points",why,1e3*(t-s.from),100*metres,s.peak,Self.length(s.velocity),s.points))
        guard forward==nil,let flat,why=="stopped" || why=="ran backward",metres>=Self.mention else{return []}
        guard metres>=Self.learnDistance else{return [.refused(String(format:"%.1f cm is too short",100*metres))]}
        let line=s.distance/metres,stray=s.path.map{Self.length($0-line*Self.dot($0,line))}.max() ?? 0
        guard stray<=Self.learnStraight*metres else{return [.refused(String(format:"it strayed %.1f cm from a straight line",100*stray))]}
        guard let ahead=Self.along(s.distance,flat) else{return [.refused("it went up or down, not along the desk")]}
        // The pointer starts once the case lies still again, so what's left of the teaching slide doesn't move it.
        forward=ahead;settling=true;notes.append("learned forward from that slide")
        return [.learned]
    }
    // The case lies on the desk: the first time, that's the desk; then how it lies is followed, or it was laid another way.
    private mutating func lie(_ t:Double,_ down:SIMD3<Double>,since:Double)->[Event]{
        guard let flat else{
            self.flat=down
            if let savedFlat,let savedForward,Self.degrees(down,savedFlat)<=30{forward=Self.along(savedForward,down)}
            notes.append(forward==nil ? "lying flat; slide it away from you once to set forward":"lying flat, the way forward was set")
            return [.laid]
        }
        // Picked up since it last lay flat: it may come down turned, or resting another way.
        let off=Self.degrees(down,flat),handled=handledAt>lastLying
        if off<=Self.flatTrack{
            if handled,let c=carried,let turned=Self.along(c,flat),let before=forward,Self.degrees(turned,before)>=1{
                forward=turned;notes.append(String(format:"set down turned %.0f°; forward turned with it",Self.degrees(turned,before)))
            }
            carried=nil
            self.flat=Self.unit(flat+(down-flat)*0.002) ?? flat
        }else if handled || off>=Self.relay,t-since>=(handled ? Self.relayHandled:Self.relayFor){
            self.flat=down;forward=(carried ?? forward).flatMap{Self.along($0,down)};carried=nil;slide=nil
            notes.append(String(format:"laid down %.0f° differently%@",off,forward==nil ? "; slide it away from you once to set forward":""))
            return [.laid]
        }
        return []
    }
    // Lifting the front (pitch above zero) or back scrolls; tipping it onto its left side (roll above zero) or right switches spaces.
    private mutating func tilts(_ t:Double,_ down:SIMD3<Double>,dt:Double,turning:Double,jolt:Double)->[Event]{
        if turning>Self.handleRotation || jolt>Self.handleJolt || flat.map({Self.degrees(down,$0)>Self.handleTilt}) ?? false{handledAt=t}
        if turning>Self.steadyRotation{steadySince=nil}else{steadySince=steadySince ?? t}
        guard let axes else{
            var events:[Event]=[]
            if scrolling{events.append(.scrollEnded)}
            scrolling=false;scrollVelocity=0;spaceLatched=false;scrollFrom=nil;spaceFrom=nil
            return events
        }
        pitch=asin(max(-1,min(1,Self.dot(axes.forward,down))))*180 / .pi
        roll=asin(max(-1,min(1,Self.dot(axes.right,down))))*180 / .pi
        var events:[Event]=[]
        // A tilt starts from lying on the desk, not from a case that has been picked up since.
        let fromDesk=t-lastLying<=Self.fromDesk && handledAt<lastLying,steady=steadySince.map{t-$0} ?? 0
        if spaceLatched{if abs(roll)<Self.spaceRearm{spaceLatched=false}}
        else if !scrolling,abs(roll)>=Self.spaceAngle,abs(roll)>=Self.dominance*abs(pitch),fromDesk || spaceFrom != nil{
            let from=spaceFrom ?? t;spaceFrom=from
            if t-from>=Self.spaceEngage,steady>=Self.spaceEngage,handledAt<lastLying{
                spaceLatched=true;spaceFrom=nil;events.append(.space(roll>0 ? -1:1))
                notes.append(String(format:"tipped %.0f° to the %@: one space %@",abs(roll),roll>0 ? "left":"right",roll>0 ? "left":"right"))
            }
        }else{spaceFrom=nil}
        if scrolling{
            if abs(pitch)<Self.scrollZero{scrollBelow=scrollBelow ?? t}else{scrollBelow=nil}
            if handledAt==t{
                scrolling=false;scrollVelocity=0;scrollBelow=nil;events.append(.scrollEnded);notes.append("scroll ended: picked up")
            }else if let below=scrollBelow,t-below>=Self.scrollRelease{
                scrolling=false;scrollVelocity=0;scrollBelow=nil;events.append(.scrollEnded);notes.append("scroll ended: back flat")
            }else{
                let target=(pitch<0 ? -1:1)*min(Self.fastest,Self.scrollGain*pow(max(0,abs(pitch)-Self.scrollZero),2)),rise=Self.scrollRise*dt
                scrollVelocity=target*scrollVelocity<=0 ? max(-rise,min(rise,target)):abs(target)>abs(scrollVelocity) ? scrollVelocity+max(-rise,min(rise,target-scrollVelocity)):target
            }
        }else if !spaceLatched,abs(pitch)>=Self.scrollStart,abs(pitch)>=Self.dominance*abs(roll),fromDesk || scrollFrom != nil{
            let from=scrollFrom ?? t;scrollFrom=from
            if t-from>=Self.scrollEngage,steady>=Self.scrollEngage,handledAt<lastLying{
                scrolling=true;scrollFrom=nil;scrollBelow=nil;events.append(.scrollBegan)
                notes.append(String(format:"scroll began: %@ lifted %.0f°",pitch>0 ? "front":"back",abs(pitch)))
            }
        }else{scrollFrom=nil}
        return events
    }

    static func dot(_ a:SIMD3<Double>,_ b:SIMD3<Double>)->Double{(a*b).sum()}
    static func cross(_ a:SIMD3<Double>,_ b:SIMD3<Double>)->SIMD3<Double>{SIMD3(a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x)}
    static func length(_ v:SIMD3<Double>)->Double{(v*v).sum().squareRoot()}
    static func length(_ v:SIMD2<Double>)->Double{(v*v).sum().squareRoot()}
    static func unit(_ v:SIMD3<Double>)->SIMD3<Double>?{let n=length(v);return n>1e-9 && n.isFinite ? v/n:nil}
    static func degrees(_ a:SIMD3<Double>,_ b:SIMD3<Double>)->Double{acos(max(-1,min(1,dot(a,b)/max(length(a)*length(b),1e-12))))*180 / .pi}
    // The part of `v` along the desk, as a direction, if most of `v` lies along it.
    static func along(_ v:SIMD3<Double>,_ down:SIMD3<Double>)->SIMD3<Double>?{
        let n=length(v),p=v-down*dot(v,down),m=length(p)
        return n>1e-9 && m>=0.7*n ? p/m:nil
    }
}

func runClosedCaseDeskChecks(fixtures:URL?) throws {
    typealias Desk=ClosedCaseDesk
    // Sensor times start at 1000 s. A sensor frame like the recorded AirPods' (Tests/TapFixtures.csv, lying on a table): the reading points down, about
    // (0.77, 0.43, 0.47), and the gyroscope is right-handed, so turning right turns the sensor about the reading (handedness 1).
    let up=Desk.unit(SIMD3(-0.767,-0.426,-0.465))!
    let ahead=Desk.unit(Desk.cross(up,SIMD3(0,0,1)))!,right=Desk.cross(ahead,up)
    func body(_ w:SIMD3<Double>)->SIMD3<Double>{right*w.x+ahead*w.y+up*w.z}
    func turned(_ v:SIMD3<Double>,_ k:SIMD3<Double>,_ degrees:Double)->SIMD3<Double>{
        let a=degrees * .pi/180;return v*cos(a)+Desk.cross(k,v)*sin(a)+k*Desk.dot(k,v)*(1-cos(a))
    }
    // The world: x to the right, y away from the person, z up. Each moment says how far the sensor has moved (metres), and how
    // the case is tipped about a world axis through the edge it rests on, `lever` from that edge to the sensor, which carries
    // the sensor along. Tremor is a hand's, in degrees a second.
    struct Moment{var at=SIMD3<Double>.zero;var axis=SIMD3<Double>(1,0,0);var angle=0.0;var tremor=0.0;var lever=SIMD3<Double>(0,0.025,0.01)}
    func motion(_ seconds:Double,rate:Double=200,gap:ClosedRange<Double>?=nil,_ shape:(Double)->Moment)->[[Double]]{
        var seed:UInt64=7
        func noise(_ size:Double)->SIMD3<Double>{
            func uniform()->Double{seed=seed&*6364136223846793005&+1442695040888963407;return Double(seed>>11)/Double(1<<53)}
            func one()->Double{(uniform()+uniform()+uniform()+uniform()-2)*size*1.7}
            return SIMD3(one(),one(),one())
        }
        let bias=SIMD3(0.5,0.7,-0.2),h=0.002
        func place(_ t:Double)->SIMD3<Double>{let m=shape(t);return m.at+turned(m.lever,m.axis,m.angle)-m.lever}
        return (0..<Int((seconds*rate).rounded())).compactMap{i->[[Double]]? in
            let t=Double(i)/rate
            if let gap,gap.contains(t){return nil}
            let m=shape(t),a=(place(t+h)-place(t)*2+place(t-h))/(h*h),shake=m.tremor*sin(2 * .pi*9*t)
            let spin=m.axis*((shape(t+h).angle-shape(t-h).angle)/(2*h))+SIMD3(1,0.6,0.3)*shake
            let reading=body(turned(SIMD3(0,0,-1)-a/Desk.standardGravity,m.axis,-m.angle))+noise(0.0015)+SIMD3(0.003,0,0)*shake
            let gyro=body(turned(spin,m.axis,-m.angle))+bias+noise(0.15),stamp=1e9+t*1e6
            return [[0,12,stamp-2.5e5/rate,0,gyro.x*1e5,gyro.y*1e5,gyro.z*1e5],[0,11,stamp,0,reading.x*1e5,reading.y*1e5,reading.z*1e5]]
        }.flatMap{$0}
    }
    // Minimum-jerk moves: `distance` over `span` from `from`.
    func glide(_ t:Double,from:Double,span:Double,distance:Double)->Double{
        let s=max(0,min(1,(t-from)/span));return distance*s*s*s*(10-15*s+6*s*s)
    }
    func ease(_ x:Double)->Double{let s=min(1,max(0,x));return s*s*s*(10-15*s+6*s*s)}
    // Points a slide should move, from its true speed, as the desk counts them.
    func expected(span:Double,distance:Double)->Double{
        stride(from:0.0,to:span,by:1e-4).reduce(0.0){sum,t in
            let s=t/span,v=distance/span*30*s*s*(1-s)*(1-s)
            return sum+v*1e-4*Desk.pointsPerMetre*(1+min(v,Desk.speedCap)/Desk.speedReference)
        }
    }
    struct Run{
        var desk:Desk;var events:[(t:Double,event:Desk.Event)]=[];var moves:[(t:Double,moved:SIMD2<Double>)]=[];var speeds:[(t:Double,v:Double)]=[]
        var total:SIMD2<Double>{moves.reduce(.zero){$0+$1.moved}}
        func total(from:Double,to:Double=1e9)->SIMD2<Double>{moves.filter{$0.t>=from && $0.t<to}.reduce(.zero){$0+$1.moved}}
        func count(_ event:Desk.Event)->Int{events.filter{$0.event==event}.count}
        var spaces:[Int]{events.compactMap{if case .space(let way)=$0.event{return way};return nil}}
    }
    // The case as saved from an earlier slide away: forward is the reading's change for a push away from the person.
    let known=Desk(flat:-up,forward:-ahead)
    func run(_ rows:[[Double]],batch:Int=4,desk:Desk?=nil,hold:Double?=nil)->Run{
        var result=Run(desk:desk ?? known);result.desk.bias=SIMD3(0.5,0.7,-0.2)
        var index=0
        while index<rows.count{
            let slice=Array(rows[index..<min(rows.count,index+batch)]);index+=batch
            let t=((slice.last?[2] ?? 0)-1e9)*1e-6
            if let hold,t>=hold,t<hold+0.03{result.desk.hold(until:1e3+hold+0.2)}
            result.events+=result.desk.feed(slice).map{(t:t,event:$0)}
            result.moves.append((t:t,moved:result.desk.takeMoved()));result.speeds.append((t:t,v:result.desk.scrollVelocity))
        }
        return result
    }
    func near(_ value:Double,_ target:Double,_ share:Double)->Bool{abs(value-target)<=abs(target)*share}
    func slideAway(_ t:Double)->Moment{Moment(at:SIMD3(0,glide(t,from:1,span:0.4,distance:0.06),0))}

    let still=run(motion(3){_ in Moment()})
    guard still.events.map(\.event)==[.laid],Desk.length(still.total)<1,still.speeds.allSatisfy({$0.v==0}) else{
        throw LessonError.message("A case lying still must lie flat once and move nothing: \(still.events), \(still.total).")
    }
    // Slides away, to the right, and right then straight back, each counted from its true speed within a quarter.
    let away=expected(span:0.4,distance:0.06)
    let pushed=run(motion(3,slideAway))
    guard near(-pushed.total.y,away,0.25),abs(pushed.total.x)<0.1*away,Desk.length(pushed.total(from:1.7))<2 else{
        throw LessonError.message("A slide away must move the pointer up about \(Int(away)) points, then stop: \(pushed.total), \(pushed.total(from:1.7)) after.")
    }
    let rightward=motion(3){t in Moment(at:SIMD3(glide(t,from:1,span:0.4,distance:0.06),0,0))}
    let sideways=run(rightward)
    guard near(sideways.total.x,away,0.25),abs(sideways.total.y)<0.1*away else{
        throw LessonError.message("A slide to the right must move the pointer right: \(sideways.total).")
    }
    guard run(rightward,desk:Desk(flat:-up,forward:-ahead,handedness:-1)).total.x<0 else{throw LessonError.message("The other handedness must mirror left and right.")}
    let both=run(motion(4){t in Moment(at:SIMD3(glide(t,from:1,span:0.35,distance:0.04)-glide(t,from:1.35,span:0.35,distance:0.04),0,0))})
    let leg=expected(span:0.35,distance:0.04)
    guard both.total(from:0,to:1.36).x>0.6*leg,both.total(from:1.36).x < -0.6*leg,abs(both.total.x)<0.3*leg else{
        throw LessonError.message("Right and straight back left must move the pointer there and back: \(both.total(from:0,to:1.36)), \(both.total(from:1.36)).")
    }
    // A slow slide still moves, and the same slide gives about the same at 100 Hz, across a 70 ms drop, or in other batches.
    let slow=run(motion(4){t in Moment(at:SIMD3(0,glide(t,from:1,span:1,distance:0.03),0))}),slowExpected=expected(span:1,distance:0.03)
    guard -slow.total.y>0.5*slowExpected,-slow.total.y<1.3*slowExpected else{
        throw LessonError.message("A slow slide must move about \(Int(slowExpected)) points, not \(Int(-slow.total.y)): \(slow.desk.notes).")
    }
    var shares:[String]=[]
    for (name,rows) in [("100 Hz",motion(3,rate:100,slideAway)),("a 70 ms drop",motion(3,gap:1.12...1.19,slideAway))]{
        let total=run(rows).total
        guard near(-total.y,away,0.3) else{throw LessonError.message("A slide at \(name) moved \(total), not about \(Int(away)) points up.")}
        shares.append(String(format:"%.0f%% at %@",-100*total.y/away,name))
    }
    let slideRows=motion(3,slideAway)
    guard [1,9].allSatisfy({abs(run(slideRows,batch:$0).total.y-pushed.total.y)<1}) else{throw LessonError.message("A slide must not depend on batch size.")}
    // A tap pushes the case down and the desk pushes it back: nothing moves, and the case still rests on the desk.
    let tap=run(motion(3){t in
        let s=(t-1.5)/0.015,dip=s>0 && s<1 ? pow(sin(.pi*s),2):0
        return Moment(at:SIMD3(0.000005*dip,0,-0.00005*dip))
    })
    guard Desk.length(tap.total)<3,tap.desk.restedBefore(1e3+1.5,for:0.12) else{
        throw LessonError.message("A tap must move nothing and leave the case resting: \(tap.total).")
    }
    // Two firm taps 0.2 s apart, as in a double click: neither is a lift, and both find the case resting.
    let double=run(motion(3){t in
        func dip(_ from:Double)->Double{let s=(t-from)/0.015;return s>0 && s<1 ? pow(sin(.pi*s),2):0}
        return Moment(at:SIMD3(0,0,-0.0003*(dip(1.5)+dip(1.7))))
    })
    guard Desk.length(double.total)<3,double.desk.restedBefore(1e3+1.5,for:0.12),double.desk.restedBefore(1e3+1.7,for:0.03) else{
        throw LessonError.message("Firm taps in a double click must move nothing and both find the case resting: \(double.total).")
    }
    let held=run(slideRows,hold:0.9)
    guard -held.total.y<0.6*away else{throw LessonError.message("A slide starting while a tap holds the pointer must lose its start: \(held.total).")}
    // Lifted off the desk, carried 8 cm with a hand's tremor and set down: nothing moves, and a tap just after doesn't count.
    let carried=run(motion(4){t in
        let lift=ease((t-1)/0.25)-ease((t-2)/0.25)
        return Moment(at:SIMD3(glide(t,from:1.3,span:0.5,distance:0.08),0,0.03*lift),axis:SIMD3(0,1,0),angle:3*lift,tremor:t>1 && t<2.25 ? 1.5:0)
    })
    guard Desk.length(carried.total)<6,carried.count(.scrollBegan)==0,carried.spaces.isEmpty,!carried.desk.restedBefore(1e3+2.3,for:0.12) else{
        throw LessonError.message("A case lifted, carried and set down must move nothing: \(carried.total), \(carried.events).")
    }
    // Lift the front 20° about its back edge and hold: scroll up at gain·15² a second until it's down again. Then the back.
    let front=run(motion(5){t in Moment(axis:SIMD3(1,0,0),angle:20*(ease((t-1)/0.3)-ease((t-2.6)/0.3)))})
    let holding=front.speeds.filter{$0.t>1.8 && $0.t<2.5}
    guard front.count(.scrollBegan)==1,front.count(.scrollEnded)==1,!holding.isEmpty,holding.allSatisfy({near($0.v,Desk.scrollGain*225,0.1)}),
          front.speeds.filter({$0.t>3.3}).allSatisfy({$0.v==0}),front.spaces.isEmpty,Desk.length(front.total)<5 else{
        throw LessonError.message("Lifting the front 20° must scroll up steadily, then stop: \(front.events), \(holding.map(\.v).max() ?? 0), moved \(front.total).")
    }
    let back=run(motion(5){t in Moment(axis:SIMD3(1,0,0),angle:-20*(ease((t-1)/0.3)-ease((t-2.6)/0.3)),lever:SIMD3(0,-0.025,0.01))})
    guard back.count(.scrollBegan)==1,back.speeds.contains(where:{$0.v<0}),!back.speeds.contains(where:{$0.v>0}),Desk.length(back.total)<5 else{
        throw LessonError.message("Lifting the back must scroll the other way: \(back.events), moved \(back.total).")
    }
    // Tip it onto its left side, hold, back; then onto its right side: one space each way, and no scroll.
    let tipped=run(motion(6){t in
        let angle = -30*(ease((t-1)/0.25)-ease((t-2)/0.25))+30*(ease((t-3.5)/0.25)-ease((t-4.5)/0.25))
        return Moment(axis:SIMD3(0,1,0),angle:angle,lever:SIMD3(angle>0 ? -0.025:0.025,0,0.01))
    })
    guard tipped.spaces==[-1,1],tipped.count(.scrollBegan)==0,Desk.length(tipped.total)<5 else{
        throw LessonError.message("Tipping left, then right, must switch one space each way and move nothing: \(tipped.events), \(tipped.total).")
    }
    // Picked up off the desk quickly, turning hard and jolting, and held at a tilt in the air: no scroll and no space.
    let picked=run(motion(5){t in
        let s=max(0,min(1,(t-1)/0.4)),wobble=sin(.pi*s)
        return Moment(at:SIMD3(0,0,0.06*ease((t-1)/0.4)),axis:Desk.unit(SIMD3(1,0.4,0))!,angle:20*ease((t-1)/0.4)+40*wobble*sin(4 * .pi*s),tremor:t>1 ? 1.5:0)
    })
    guard picked.count(.scrollBegan)==0,picked.spaces.isEmpty,Desk.length(picked.total)<6 else{
        throw LessonError.message("A case picked up and held tilted must not scroll or switch spaces: \(picked.events).")
    }
    // Learning: lying flat with nothing saved, a 6 cm slide away sets forward; a short one or a curved one doesn't.
    func learn(_ shape:(Double)->Moment)->Run{run(motion(4,shape),desk:Desk())}
    let learned=learn(slideAway)
    guard learned.events.map(\.event)==[.laid,.learned],let taught=learned.desk.forward,Desk.dot(taught,-ahead)>0.98,Desk.length(learned.total)==0 else{
        throw LessonError.message("A slide away from lying flat must teach forward, moving nothing: \(learned.events).")
    }
    let short=learn{t in Moment(at:SIMD3(0,glide(t,from:1,span:0.3,distance:0.015),0))}
    let curved=learn{t in Moment(at:SIMD3(0.02*sin(.pi*ease((t-1)/0.5)),glide(t,from:1,span:0.5,distance:0.05),0))}
    guard short.desk.forward==nil,short.events.contains(where:{if case .refused=$0.event{return true};return false}),curved.desk.forward==nil else{
        throw LessonError.message("A short or curved slide must not teach forward: \(short.events), \(curved.events).")
    }
    // Forgetting forward before the case has lain flat doesn't bring the saved forward back once it does.
    var forgot=Desk(flat:-up,forward:-ahead);forgot.forgetForward()
    guard run(motion(2){_ in Moment()},desk:forgot).desk.learning else{
        throw LessonError.message("A forgotten forward must not come back from the saved axes.")
    }
    // Saved axes come back when the case lies the same way, and not when it lies on its side.
    guard Desk(flat:-up,forward:-ahead).saved==nil,still.desk.saved != nil,run(motion(2){_ in Moment(axis:SIMD3(0,1,0),angle:90)}).desk.learning else{
        throw LessonError.message("Saved desk axes must come back only for a case lying the same way.")
    }
    // A hand left resting on the case after a slide jiggles it, so it never lies still, while gravity is read 0.01 g off along
    // the desk: the pointer must not keep moving by itself (a recorded one went on for 3.7 s).
    var jiggled=motion(5){t in Moment(at:SIMD3(0,glide(t,from:1,span:0.4,distance:0.06)+0.002*sin(2 * .pi*3*t)*(t>1.5 ? 1:0),0),tremor:t>1.5 ? 6:0)}
    for i in jiggled.indices where jiggled[i][1]==11 && (jiggled[i][2]-1e9)*1e-6>1.5{
        jiggled[i][4]+=right.x*1000;jiggled[i][5]+=right.y*1000;jiggled[i][6]+=right.z*1000
    }
    let resting=run(jiggled)
    guard near(-resting.total(from:0,to:1.5).y,away,0.3),Desk.length(resting.total(from:1.5))<0.5*away else{
        throw LessonError.message("A hand resting on the case must not carry the pointer on: \(resting.total(from:0,to:1.5)) during the slide, \(resting.total(from:1.5)) after.")
    }
    // Picked up, turned and set down resting another way, 18° from how it lay (Tests: a real one rested 17° off and never slid
    // again): once it lies still it slides again, and a slide away still moves the pointer up, as forward turned with the case.
    let replaced=run(motion(6){t in
        let lift=ease((t-1)/0.3)-ease((t-1.9)/0.3)
        return Moment(at:SIMD3(0,glide(t,from:3.6,span:0.4,distance:0.06),0.05*lift),axis:Desk.unit(SIMD3(0.45,0,1))!,angle:45*ease((t-1.2)/0.25),lever:.zero)
    })
    guard replaced.count(.laid)==2,!replaced.desk.learning,near(-replaced.total(from:3.5).y,away,0.35),abs(replaced.total(from:3.5).x)<0.25*away else{
        throw LessonError.message("A case set down turned and resting another way must slide again, away still moving up: \(replaced.events), \(replaced.total(from:3.5)), \(replaced.desk.notes).")
    }
    // Turned over about its forward axis, it keeps forward, and right is still right.
    let flipped=run(motion(5){t in Moment(at:SIMD3(glide(t,from:3.5,span:0.4,distance:0.06),0,0),axis:SIMD3(0,1,0),angle:180*ease((t-1)/0.5),lever:.zero)})
    guard flipped.count(.laid)==2,!flipped.desk.learning,flipped.total(from:3.4).x>0.6*away else{
        throw LessonError.message("A case turned over must keep forward and move right for a slide right: \(flipped.events), \(flipped.total(from:3.4)).")
    }
    // Recorded motion (Tests/TapFixtures.csv): the case lying on a table, picked up, turned upright and pointed, taps in the
    // hand and handling, and taps with the lid open, lying down. With nothing saved, and with forward as if taught lying where
    // it lies on the table, nothing moves the pointer, scrolls or switches spaces.
    var recorded=""
    if let fixtures{
        let segments=try loadClosedCaseTapFixtures(fixtures)
        let table=Desk.unit(SIMD3(0.7666,0.4259,0.4651))!,across=Desk.unit(Desk.cross(table,SIMD3(0,0,1)))!
        var replays=0,laid=Set<String>()
        for segment in segments{
            for desk in [Desk(),Desk(flat:table,forward:across)]{
                for batch in [2,5]{
                    let replay=run(segment.rows,batch:batch,desk:desk)
                    let unwanted=replay.events.filter{$0.event != .laid}
                    if replay.count(.laid)>0{laid.insert(segment.name)}
                    guard Desk.length(replay.total)<5,unwanted.isEmpty,replay.count(.laid)<=1 else{
                        throw LessonError.message("Recorded \(segment.name) must not move, scroll or switch spaces on a desk: moved \(replay.total), \(replay.events).")
                    }
                    replays+=1
                }
            }
        }
        recorded=String(format:"; %d recorded segments in %d replays never moved, scrolled or switched spaces (%d lay flat)",segments.count,replays,laid.count)
    }
    let measured=String(format:"a 6 cm slide moved %.0f%% of its %.0f points, a slow 3 cm one %.0f%%, ",-100*pushed.total.y/away,away,-100*slow.total.y/slowExpected)+shares.joined(separator:", ")
    print("PASS: desk mode (\(measured)), lying still, slides away, right, back and forth, slow, at 100 Hz, across a drop and in batches, the other handedness, a tap, a hold, a carry, scrolling both ways, a space each way, learning forward, refusing short and curved slides, forgetting it, a firm double tap, saved axes and turning the case over\(recorded)")
}
