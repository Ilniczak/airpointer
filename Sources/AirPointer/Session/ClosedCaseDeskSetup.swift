import Foundation

// The desk setup: a guided calibration before the case is used like a mouse. It measures the desk with the case lying still on
// it, then reads which way is forward from three slides away from the person and back, and which way is right from two slides
// to the right. It doesn't integrate a slide into a distance, which drifts and loses slow or jolted slides: a slide's
// direction is the line its pushes run along, and the way it went first is the way its first strong push went, so a slide
// that ends in a knock, or runs slower than the noise of the desk, still counts once its push is clear.
// Readings come from a ClosedCaseDesk of its own, with the session's gyroscope offset, in the same senses as there.
struct ClosedCaseDeskSetup {
    enum Step:Equatable{case lay,away,right,done}
    // laid: the desk is measured. slide: a slide that counted (true) or didn't, with what to say. finished: forward and right are known.
    enum Event:Equatable{case laid,slide(Bool,String),finished}
    // Lying flat and still for layFor measures the desk.
    static let layFor=1.0,restTurning=8.0,restTilt=5.0
    // A slide starts when the push along the desk, smoothed over smoothFor, passes slideStart, and ends after quietFor under
    // slideQuiet, or at longest. It counts from leadFor before its start, so the push's first rise is in it.
    static let smoothFor=0.03,slideStart=0.035,slideQuiet=0.018,quietFor=0.3,longest=4.0,leadFor=0.12
    // Turning faster than knock or tilting past lift ends what counts of a slide: the case was knocked, picked up or set down.
    // What's left must last shortest.
    static let knock=200.0,lift=15.0,shortest=0.12
    // A slide counts when its pushes run along one line (line of their spread) and the strongest reaches firm.
    static let line=0.7,firm=0.06
    // Slides of a step agree within agree; right is within square of a right angle to forward.
    static let agree=40.0,square=35.0
    static let awayCount=3,rightCount=2

    private(set) var step=Step.lay
    private(set) var desk=ClosedCaseDesk()
    // How long the case has lain still on the desk in the first step, 0 to 1.
    private(set) var layProgress=0.0
    // The push along the desk now, in g, smoothed: for a meter while the person slides it.
    private(set) var level=0.0
    private(set) var aways:[SIMD3<Double>]=[],rights:[SIMD3<Double>]=[]
    // The last thing to say about a slide.
    private(set) var said:String?
    private(set) var flat:SIMD3<Double>?,forward:SIMD3<Double>?,handedness:Double?
    var notes:[String]=[]
    var bias:SIMD3<Double>{get{desk.bias}set{desk.bias=newValue}}

    private var lyingFrom:Double?,last:Double?
    private var recent:[(t:Double,across:SIMD3<Double>,turning:Double,tilt:Double)]=[]
    private var slide:[(t:Double,across:SIMD3<Double>,turning:Double,tilt:Double)]?,quietSince:Double?

    init(){desk.trace=[]}
    // Where the setup has got and what it reads now, for the log.
    private(set) var readings=0,lastReading:(turning:Double,tilt:Double,lying:Bool)?
    var status:String{
        let r=lastReading.map{String(format:"turning %.1f°/s, tilt %.1f°, lying %@",$0.turning,$0.tilt,$0.lying ? "yes":"no")} ?? "no readings along the desk"
        return String(format:"%@, lay %.0f%%, push %.3f g, %d readings, desk %@, %@",
                      "\(step)",100*layProgress,level,readings,desk.flat==nil ? "not measured":"measured",r)
    }
    var count:Int{step == .away ? aways.count:step == .right ? rights.count:0}
    var needed:Int{step == .away ? Self.awayCount:step == .right ? Self.rightCount:0}

    mutating func feed(_ rows:[[Double]])->[Event]{
        _=desk.feed(rows);desk.notes=[]
        let readings=desk.trace ?? [];desk.trace=[]
        return readings.flatMap{read($0)}
    }
    private mutating func read(_ r:(t:Double,across:SIMD3<Double>,turning:Double,tilt:Double,lying:Bool))->[Event]{
        let dt=last.map{min(0.05,max(0,r.t-$0))} ?? 0;last=r.t
        readings+=1;lastReading=(r.turning,r.tilt,r.lying)
        level+=(D.length(r.across)-level)*min(1,dt/Self.smoothFor)
        switch step {
        case .lay:
            // The case has lain on the desk once, and stays about as still: the reading's own noise (Tests: up to 0.04 g in a
            // single reading on a desk) mustn't start the count over, so a moment's movement only takes some of it back.
            if r.lying{lyingFrom=lyingFrom ?? r.t}
            let still=lyingFrom != nil && desk.flat != nil && level<Self.slideQuiet && r.turning<Self.restTurning && r.tilt<Self.restTilt
            layProgress=max(0,min(1,layProgress+(still ? dt:-2*dt)/Self.layFor))
            guard layProgress>=1 else{return []}
            flat=desk.flat;step = .away;recent=[];slide=nil
            notes.append("desk measured lying flat")
            return [.laid]
        case .away,.right:
            let sample=(t:r.t,across:r.across,turning:r.turning,tilt:r.tilt)
            recent.append(sample);while let first=recent.first,r.t-first.t>Self.leadFor{recent.removeFirst()}
            if slide==nil{
                if level>Self.slideStart{slide=recent;quietSince=nil}
                return []
            }
            slide!.append(sample)
            if level<Self.slideQuiet{quietSince=quietSince ?? r.t}else{quietSince=nil}
            guard let from=slide?.first?.t,quietSince.map({r.t-$0>=Self.quietFor}) ?? false || r.t-from>=Self.longest else{return []}
            let samples=slide!.filter{$0.t<=(quietSince ?? r.t)};slide=nil;quietSince=nil
            return finish(samples)
        case .done:
            return []
        }
    }
    // A slide is over: which way it went, and whether it counts for this step.
    private mutating func finish(_ samples:[(t:Double,across:SIMD3<Double>,turning:Double,tilt:Double)])->[Event]{
        guard let flat else{return []}
        switch Self.direction(samples,flat:flat){
        case .failure(let why):
            said=why;notes.append("slide didn't count: \(why)");return [.slide(false,why)]
        case .success(let way):
            if step == .right,let forward{
                let angle=D.degrees(way,forward)
                guard abs(angle-90)<=Self.square else{
                    let why="That went toward or away from you. Slide it to your right, then back."
                    said=why;notes.append(String(format:"right slide didn't count: %.0f° from forward",angle));return [.slide(false,why)]
                }
            }
            if step == .away{aways.append(way)}else{rights.append(way)}
            var ways=step == .away ? aways:rights
            let need=step == .away ? Self.awayCount:Self.rightCount
            said=nil;notes.append(String(format:"%@ slide %d counted",step == .away ? "away":"right",ways.count))
            var events:[Event]=[.slide(true,"")]
            guard ways.count>=need else{return events}
            // One that went another way, as a slide started toward the person, is dropped and done again.
            let mean=D.unit(ways.reduce(.zero,+)) ?? way
            if let worst=ways.indices.max(by:{D.degrees(ways[$0],mean)<D.degrees(ways[$1],mean)}),D.degrees(ways[worst],mean)>Self.agree{
                ways.remove(at:worst)
                if step == .away{aways=ways}else{rights=ways}
                let why="One slide went another way. Do it once more."
                said=why;notes.append("a slide disagreed with the others; one more");events=[.slide(false,why)]
                return events
            }
            if step == .away{
                forward=D.along(mean,flat);step = .right
                notes.append("forward set from \(ways.count) slides")
            }else if let forward{
                handedness=D.dot(D.cross(flat,forward),mean)<0 ? -1:1;step = .done
                notes.append("right set from \(ways.count) slides, handedness \(Int(handedness!))")
                events.append(.finished)
            }
            return events
        }
    }
    enum Direction:Equatable{case success(SIMD3<Double>),failure(String)}
    // The way a slide went: the line its pushes ran along, and the way of its first strong push.
    static func direction(_ all:[(t:Double,across:SIMD3<Double>,turning:Double,tilt:Double)],flat:SIMD3<Double>)->Direction{
        // A knock or a lift ends what counts, a moment before it shows.
        var samples=all
        if let cut=all.firstIndex(where:{$0.turning>knock || $0.tilt>lift}){
            let at=all[cut].t-0.05;samples=all.filter{$0.t<at}
        }
        guard let first=samples.first,let lastT=samples.last?.t,lastT-first.t>=shortest else{
            return .failure("Keep it flat on the desk while it slides, without lifting or knocking it.")
        }
        guard let e1=D.unit(D.cross(flat,abs(flat.x)<0.9 ? SIMD3(1,0,0):SIMD3(0,1,0))) else{return .failure("The desk isn't measured.")}
        let e2=D.cross(flat,e1)
        var sxx=0.0,syy=0.0,sxy=0.0
        for s in samples{let x=D.dot(s.across,e1),y=D.dot(s.across,e2);sxx+=x*x;syy+=y*y;sxy+=x*y}
        let mid=(sxx+syy)/2,spread=((sxx-syy)*(sxx-syy)/4+sxy*sxy).squareRoot(),big=mid+spread,small=mid-spread
        guard big>0,big/(big+max(0,small))>=line else{return .failure("It went more than one way. Slide it in a straight line.")}
        let angle=0.5*atan2(2*sxy,sxx-syy),axis=e1*cos(angle)+e2*sin(angle)
        // The push along that line, smoothed, and the way of the first that reaches half the strongest.
        var smooth=0.0,previous=first.t,along:[Double]=[]
        for s in samples{smooth+=(D.dot(s.across,axis)-smooth)*min(1,max(0,s.t-previous)/0.02);previous=s.t;along.append(smooth)}
        let strongest=along.map(abs).max() ?? 0
        guard strongest>=firm else{return .failure("That was too gentle. Slide it a little quicker, about a hand’s width.")}
        guard let start=along.first(where:{abs($0)>=0.5*strongest}) else{return .failure("It went more than one way. Slide it in a straight line.")}
        return .success(axis*(start<0 ? -1:1))
    }
    // The desk as the setup found it, to save and to point with.
    var saved:[String:Any]?{
        guard step == .done,let flat,let forward,let handedness else{return nil}
        return ["flat":[flat.x,flat.y,flat.z],"forward":[forward.x,forward.y,forward.z],"handedness":handedness,"set_up":true]
    }
    private typealias D=ClosedCaseDesk
}

func runClosedCaseDeskSetupChecks() throws {
    typealias D=ClosedCaseDesk
    // The recorded AirPods' frame lying on a table: the reading points down, about (0.77, 0.43, 0.47).
    let down=D.unit(SIMD3(0.767,0.426,0.465))!
    let forwardTruth=D.unit(D.cross(down,SIMD3(0,0,1)))!
    var seed:UInt64=7
    func noise(_ size:Double)->Double{seed=seed&*6364136223846793005&+1442695040888963407;return (Double(seed>>11)/Double(1<<53)*2-1)*size}
    func shake(_ size:Double)->SIMD3<Double>{SIMD3(noise(size),noise(size),noise(size))}
    // A scene at 200 Hz: rest, then slides out and back along a reading direction, each a minimum-jerk move of `metres` over
    // `seconds` each way. A knock at the end of a slide turns the case fast for a moment and jolts it.
    struct Move{var way:SIMD3<Double>;var metres:Double;var seconds:Double;var knock=false;var back=true}
    func scene(rest:Double,moves:[Move],gap:Double=0.8,rub:Double=0.012)->[[Double]]{
        var rows:[[Double]]=[],t=0.0,seq=0.0
        let bias=SIMD3(0.4,0.9,-0.1),h=0.005
        func emit(_ accel:SIMD3<Double>,_ gyro:SIMD3<Double>){
            seq+=1;let stamp=1e9+t*1e6
            rows.append([seq,12,stamp,t,gyro.x*1e5,gyro.y*1e5,gyro.z*1e5])
            seq+=1;rows.append([seq,11,stamp+100,t,accel.x*1e5,accel.y*1e5,accel.z*1e5])
            t+=h
        }
        func still(_ seconds:Double){for _ in 0..<Int(seconds/h){emit(down+shake(0.003),bias+shake(0.1))}}
        func glide(_ m:Move,sign:Double){
            let n=Int(m.seconds/h)
            for i in 0..<n{
                let s=Double(i)/Double(n),a=m.metres/(m.seconds*m.seconds)*(60*s-180*s*s+120*s*s*s)/D.standardGravity
                emit(down+m.way*(a*sign)+shake(rub),bias+shake(2))
            }
        }
        still(rest)
        for m in moves{
            glide(m,sign:1)
            if m.knock{for _ in 0..<6{emit(down+shake(0.4),bias+SIMD3(300,0,0)+shake(20))}}
            if m.back{glide(m,sign:-1)}
            still(gap)
        }
        return rows
    }
    func run(_ rows:[[Double]],batch:Int=6)->(ClosedCaseDeskSetup,[ClosedCaseDeskSetup.Event]){
        var setup=ClosedCaseDeskSetup();setup.bias=SIMD3(0.4,0.9,-0.1)
        var events:[ClosedCaseDeskSetup.Event]=[],i=0
        while i<rows.count{events+=setup.feed(Array(rows[i..<min(rows.count,i+batch)]));i+=batch}
        return (setup,events)
    }
    for handedness in [1.0,-1.0]{
        let right=D.unit(D.cross(down,forwardTruth))!*handedness
        let away=Move(way:forwardTruth,metres:0.08,seconds:0.45),toRight=Move(way:right,metres:0.08,seconds:0.45)
        let (setup,events)=run(scene(rest:2,moves:[away,away,away,toRight,toRight]))
        guard events.first == .laid,events.last == .finished,setup.step == .done,let forward=setup.forward,setup.handedness==handedness else{
            throw LessonError.message("The desk setup didn't finish from three slides away and two to the right (handedness \(handedness)): \(events), \(setup.notes).")
        }
        guard D.degrees(forward,forwardTruth)<10 else{throw LessonError.message(String(format:"The desk setup found forward %.0f° off.",D.degrees(forward,forwardTruth)))}
        var desk=ClosedCaseDesk(flat:setup.flat,forward:setup.forward,handedness:setup.handedness!)
        _=desk.feed(scene(rest:1,moves:[]))
        guard let axes=desk.axes,D.degrees(axes.right,right)<10 else{throw LessonError.message("A desk set up this way doesn't put right where it was slid.")}
    }
    // A slow, gentle slide, or a slide away offered when right is asked, doesn't count; one that ends in a knock does.
    let gentle=run(scene(rest:2,moves:[Move(way:forwardTruth,metres:0.01,seconds:0.8)])).1
    guard gentle.contains(.laid),!gentle.contains(where:{if case .slide(true,_)=$0{return true};return false}) else{
        throw LessonError.message("A gentle 1 cm slide shouldn't count: \(gentle).")
    }
    let knocked=run(scene(rest:2,moves:[Move(way:forwardTruth,metres:0.08,seconds:0.45,knock:true,back:false)])).0
    guard knocked.aways.count==1,D.degrees(knocked.aways[0],forwardTruth)<15 else{
        throw LessonError.message("A slide that ends in a knock should still count the way it went: \(knocked.notes).")
    }
    let away=Move(way:forwardTruth,metres:0.08,seconds:0.45)
    let wrong=run(scene(rest:2,moves:[away,away,away,away])).0
    guard wrong.step == .right,wrong.rights.isEmpty,wrong.said?.contains("toward or away") == true else{
        throw LessonError.message("A slide away when right is asked shouldn't count: \(wrong.notes).")
    }
    // A slide started toward the person among the three is dropped and asked for again.
    let toward=Move(way:-forwardTruth,metres:0.08,seconds:0.45,back:true)
    let mixed=run(scene(rest:2,moves:[away,toward,away])).0
    guard mixed.step == .away,mixed.aways.count==2 else{throw LessonError.message("A slide the other way should be asked for again: \(mixed.notes).")}
    // Batches of any size give the same result.
    let rows=scene(rest:2,moves:[away,away,away])
    guard run(rows,batch:1).0.forward.map({D.degrees($0,run(rows,batch:40).0.forward ?? .zero)<1}) == true else{
        throw LessonError.message("The desk setup should not depend on how readings are batched.")
    }
    print("PASS: desk setup: measured lying flat, forward from three slides away and right from two, both handednesses, a gentle slide refused, a knocked one counted, a slide away offered as right refused, one the other way asked again, batch sizes")
}
