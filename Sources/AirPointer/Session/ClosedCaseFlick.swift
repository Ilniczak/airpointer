import Foundation
import AppKit
import CoreGraphics
import IOKit
import JavaScriptCore

// Flicks. Flick the closed case twice the same way, out and back each time, to run that way's shortcut: left and right go
// to the space beside this one, down opens Mission Control, and up starts or stops dictating in Wispr Flow. The aim is
// measured without the twist (Grip.twist in Orientation.js), so twisting to scroll doesn't flick. Flicks are read from where
// the aim turns around along one axis: out from a base, back near it, out about as far again and back, quick and close
// together. They count once the hand settles back near the base, so the way that runs is the one the hand came back from: a
// quick aim to the right and then two flicks to the left runs left. A single flick, slow sweeps and pointing run nothing, and
// swinging the case to and fro rarely does (a swing that starts at one end is two flicks by its shape). Angles are in degrees,
// times in sensor seconds.
struct ClosedCaseFlick {
    enum Way:String,CaseIterable{case left,right,up,down}
    // A turning point counts once the aim has come turnAround back from the furthest it went, and that point moves on only
    // for more than `jitter`, so a hand's tremor neither turns nor stretches a pause. Where the aim rested restFor or longer
    // and then went on the same way is a turning point too, so flicks can start where a hand rested after flicking the
    // other way: right twice and then left twice runs right and then left.
    static let turnAround=1.5,jitter=0.5,restFor=0.2
    // Each flick goes out at least `reach`. The first comes back to within backShare of how far it went and overshoots the
    // base by at most `overshoot` of it, and the two go out alike, the bigger at most `alike` times the smaller. They're
    // judged once the second has come halfBack of the way back.
    static let reach=10.0,backShare=0.4,overshoot=0.5,alike=2.0,halfBack=0.5
    // Going out takes at most outFor and reaches outQuick at some point, and at least outShare of the faster way back;
    // coming back takes at most backFor and reaches backQuick, as a hand flicks the case out and lets it come back more
    // slowly. The aim stays at each turn at most pauseFor, and both flicks take at most totalFor.
    static let outFor=0.4,backFor=0.5,pauseFor=0.25,totalFor=1.4,outQuick=80.0,backQuick=40.0,outShare=0.5
    // Together they aim the other way at most straightShare of the smaller flick, and twist at most twistShare of the bigger.
    // A wrist flicking the case turns it a little with the flick, up to 0.9 as far in recorded flicks, while twisting to
    // scroll turns it at least 2.5 times as far as it aims.
    static let straightShare=0.75,twistShare=1.2
    // A hand that had been calm restBase on its way out flicks from where it rested. A base the aim swung into quickly, at
    // least swungShare of the first flick, needs a pause of baseFor there, unless it's where a double flick that ran came
    // back to: a hand flicking twice in a row pauses between, one swinging the case to and fro doesn't. Flicks from a base
    // it paused at less than swungPause need the hand to settle swungSettle before they run, unless it had been calm
    // restBase there.
    static let restBase=0.15,swungShare=0.5,baseFor=0.08,swungPause=0.25,swungSettle=0.2
    // A base the aim came into, within windFor before it, from stillShare of the first flick or more on the flicks' side, at
    // least windSpeedShare as fast as the slower flick went out, needs the hand to have stopped there: slower than stillSpeed
    // along the axis for stillFor, within nearShare of the first flick from the base. A swing to and fro doesn't stop where
    // it turns, and its first half swing from rest is too short to count as swung into.
    static let stillShare=0.45,windFor=0.4,windSpeedShare=0.6,stillSpeed=20.0,stillFor=0.08,nearShare=0.3
    // Then the hand settles, aiming slower than calmAim (smoothed over rateSmoothing) for settleFor, within settleWithin of
    // being judged. The flicks count if it has come at least settleBack of the second one back by then.
    static let calmAim=30.0,rateSmoothing=0.04,settleFor=0.06,settleWithin=1.0,settleBack=0.5
    // Speeds are measured over at least speedSpan; across a drop over maximumGap the aim jumps; `memory` of motion is kept.
    static let speedSpan=0.02,maximumGap=0.2,memory=2.0

    // A read, and since when the hand had been calm then (infinity while it wasn't).
    private struct Sample{let t:Double;let twist:Double;let aim:SIMD2<Double>;var calm:Double = .infinity}
    // A turning point along one axis: when the aim was furthest, how far, when it had come turnAround back from there, and
    // whether it was a high or a low. `index` counts an axis's turning points. A rest is where the aim stayed restFor and
    // then went on the same way; its `left` is when it went on more than `jitter`.
    private struct Turn{let t:Double;let value:Double;let left:Double;let high:Bool;let index:Int;var rest=false}
    // The turning points along one axis (0 across, 1 up).
    private struct Axis{
        var start:(t:Double,value:Double)?,extreme:(t:Double,value:Double)?,rising:Bool?,rest:(t:Double,value:Double,left:Double)?
        var turns:[Turn]=[],count=0
        // The last second peak judged, and the last turning point a double flick used and when it ran, so the next one
        // starts after it.
        var judged = -1,used = -1,usedAt = -Double.infinity
        mutating func feed(_ t:Double,_ value:Double){
            guard let rising,let extreme else{
                // Until the aim first moves turnAround, where it started is the first turning point.
                guard let start else{self.start=(t,value);return}
                guard abs(value-start.value)>=ClosedCaseFlick.turnAround else{return}
                add(start.t,start.value,left:t,high:value<start.value)
                self.rising=value>start.value;self.extreme=(t,value)
                return
            }
            if rising ? value>extreme.value+ClosedCaseFlick.jitter:value<extreme.value-ClosedCaseFlick.jitter{
                if t-extreme.t>=ClosedCaseFlick.restFor{rest=(extreme.t,extreme.value,t)}
                self.extreme=(t,value)
            }
            guard let furthest=self.extreme,rising ? value<=furthest.value-ClosedCaseFlick.turnAround:value>=furthest.value+ClosedCaseFlick.turnAround else{return}
            // The last rest on the way goes in just before the turn it led to, so a turn still being judged keeps its place.
            if let rest{add(rest.t,rest.value,left:rest.left,high: !rising,rest:true);self.rest=nil}
            add(furthest.t,furthest.value,left:t,high:rising)
            self.rising = !rising;self.extreme=(t,value)
        }
        private mutating func add(_ t:Double,_ value:Double,left:Double,high:Bool,rest:Bool=false){
            turns.append(Turn(t:t,value:value,left:left,high:high,index:count,rest:rest));count+=1
            if turns.count>8{turns.removeFirst()}
        }
    }
    // A double flick waiting for the hand to settle: its axis and way (sign 1 for right and up), its second peak, how far each
    // flick went, when it began and was judged, the second peak's turning point, and how long the hand must be calm.
    private struct Waiting{let axis:Int;let sign:Double;let way:Way;let peak:Double;let first:Double;let second:Double;let began:Double;let judged:Double;let index:Int;let settleFor:Double}

    private var last:Sample?,aimRate=0.0,calmSince:Double?
    private var history:[Sample]=[],axes=[Axis(),Axis()],waiting:[Waiting]=[]
    // What happened to double flicks that came close, and the ones that ran, for the session log. The reader empties it.
    var notes:[String]=[]
    // How many reads are kept, for the check that memory stays bounded.
    var remembered:Int{history.count}

    private static func length(_ v:SIMD2<Double>)->Double{(v*v).sum().squareRoot()}

    // One motion batch: its newest time, the twist and aim from Grip.twist, and whether a flick may run (pointing, the
    // setting on, not scrolling, no tap being learned or tested). Returns the way of a double flick.
    mutating func feed(at t:Double,twist:Double,aim:SIMD2<Double>,allowed:Bool)->Way?{
        guard t.isFinite,twist.isFinite,aim.x.isFinite,aim.y.isFinite else{return nil}
        var now=Sample(t:t,twist:twist,aim:aim)
        guard let last else{self.last=now;return nil}
        let dt=t-last.t
        // Across a drop, or time going back as far, the aim jumps: start over.
        if abs(dt)>Self.maximumGap{self.last=now;aimRate=0;calmSince=nil;forget();return nil}
        if !allowed{forget()}
        guard dt>0 else{return nil}
        self.last=now
        aimRate+=(1-exp(-dt/Self.rateSmoothing))*(Self.length(aim-last.aim)/dt-aimRate)
        calmSince=aimRate<=Self.calmAim ? calmSince ?? t:nil
        guard allowed else{return nil}
        now.calm=calmSince ?? .infinity
        history.append(now)
        if history[0].t<t-Self.memory,let keep=history.firstIndex(where:{$0.t>=t-Self.memory}){history.removeFirst(keep)}
        for index in 0..<2{axes[index].feed(t,aim[index])}
        if let way=settle(now){return way}
        for index in 0..<2{judge(index,now)}
        return nil
    }
    // Once the second flick along an axis has come halfBack of the way back, checks the two against the limits; if they pass,
    // they wait for the hand to settle.
    private mutating func judge(_ index:Int,_ now:Sample){
        let turns=axes[index].turns
        // The flicks' own turns skip a short rest inside them (one no longer than a pause at a turn may be); a rest counts
        // where they start.
        let real=turns.indices.filter{!turns[$0].rest || turns[$0].left-turns[$0].t>Self.pauseFor}
        guard real.count>=3,real[real.count-3]>=1 else{return}
        let f=real[real.count-3]
        let peak=turns[real[real.count-1]],between=turns[real[real.count-2]],firstPeak=turns[f]
        var base=turns[f-1]
        guard firstPeak.index>axes[index].used,peak.index != axes[index].judged else{return}
        // A hand that rested on its way out, after aiming the same way or drifting, flicks from where it rested: the last read
        // by which it had been calm restBase, taken rateSmoothing earlier since the smoothed rate lags, until it went on.
        var rested=false
        if let calm=history.last(where:{$0.t>base.t && $0.t<firstPeak.t && $0.t-$0.calm>=Self.restBase}),
           let rest=history.first(where:{$0.t>=calm.t-Self.rateSmoothing}),
           let leave=history.first(where:{$0.t>rest.t && (firstPeak.high ? 1:-1)*($0.aim[index]-rest.aim[index])>=Self.turnAround}),leave.t<firstPeak.t{
            base=Turn(t:rest.t,value:rest.aim[index],left:leave.t,high:base.high,index:base.index);rested=true
        }
        // A base a double flick that ran used counts only where the hand rested after it ran.
        guard base.index>axes[index].used || rested && base.t>axes[index].usedAt else{return}
        let sign:Double=peak.high ? 1:-1
        let first=sign*(firstPeak.value-base.value),second=sign*(peak.value-between.value)
        guard first>=Self.reach,second>=Self.reach,sign*(peak.value-now.aim[index])>=Self.halfBack*second else{return}
        axes[index].judged=peak.index
        let way:Way=index==0 ? (sign>0 ? .right:.left):(sign>0 ? .up:.down)
        let smaller=min(first,second),bigger=max(first,second),back=sign*(between.value-base.value)
        var why:[String]=[]
        if back>Self.backShare*first{why.append("didn't come back between the flicks")}
        if back < -Self.overshoot*first{why.append(String(format:"came back %.0f° past where it started",-back))}
        if bigger>Self.alike*smaller{why.append(String(format:"went out %.0f° and %.0f°",first,second))}
        if max(firstPeak.t-base.left,peak.t-between.left)>Self.outFor{why.append("went out too slowly")}
        if max(between.t-firstPeak.left,now.t-peak.left)>Self.backFor{why.append("came back too slowly")}
        if max(firstPeak.left-firstPeak.t,between.left-between.t,peak.left-peak.t)>Self.pauseFor{why.append("paused too long")}
        if now.t-base.left>Self.totalFor{why.append("too slow altogether")}
        let outSpeed=min(fastest(index,base.t,firstPeak.t),fastest(index,between.t,peak.t)),backSpeeds=[fastest(index,firstPeak.t,between.t),fastest(index,peak.t,now.t)]
        if outSpeed<Self.outQuick{why.append("went out slowly")}
        if outSpeed<Self.outShare*(backSpeeds.max() ?? 0){why.append("came back faster than it went out")}
        if (backSpeeds.min() ?? 0)<Self.backQuick{why.append("came back slowly")}
        var low=Double.infinity,high = -Double.infinity,twisted=0.0,startTwist:Double?
        for sample in history where sample.t>=base.left-Self.speedSpan{
            low=min(low,sample.aim[1-index]);high=max(high,sample.aim[1-index])
            if let startTwist{twisted=max(twisted,abs(ClosedCaseScroll.turn(sample.twist-startTwist)))}else{startTwist=sample.twist}
        }
        if high-low>Self.straightShare*smaller{why.append(String(format:"aimed %.0f° across",high-low))}
        if twisted>Self.twistShare*bigger{why.append(String(format:"twisted %.0f°",twisted))}
        let wind=history.filter{$0.t>=base.t-Self.windFor && $0.t<=base.t}.map{sign*($0.aim[index]-base.value)/first}.max() ?? 0
        if wind>=Self.stillShare,fastest(index,base.t-Self.windFor,base.t)>=Self.windSpeedShare*outSpeed,
           still(index,near:base.value,within:Self.nearShare*first,from:base.t-Self.windFor,to:base.left)<Self.stillFor{
            why.append("swung into it without stopping")
        }
        var swung=false
        if f>=2,!rested{
            let before=turns[f-2]
            if before.index>axes[index].used,sign*(before.value-base.value)>=Self.swungShare*first,fastest(index,before.t,base.t)>=Self.outQuick{
                if base.left-base.t<Self.baseFor{why.append("swung into it without a pause")}
                swung=base.left-base.t<Self.swungPause
            }
        }
        if why.isEmpty{
            waiting.append(Waiting(axis:index,sign:sign,way:way,peak:peak.value,first:first,second:second,began:base.left,judged:now.t,index:peak.index,
                                   settleFor:swung ? Self.swungSettle:Self.settleFor))
        }else if why.count<=2{
            notes.append("not counted: \(way.rawValue), \(why.joined(separator:", "))")
        }
    }
    // Double flicks that passed count once the hand settles near where they started; the latest such one runs.
    private mutating func settle(_ now:Sample)->Way?{
        guard !waiting.isEmpty else{return nil}
        let calmFor=calmSince.map{now.t-$0} ?? -1
        var done:Waiting?
        for flicks in waiting{
            if calmFor>=flicks.settleFor{
                let back=flicks.sign*(flicks.peak-now.aim[flicks.axis])
                if back>=Self.settleBack*flicks.second{done=flicks}
                else{notes.append(String(format:"not counted: %@, settled only %.0f%% of the way back",flicks.way.rawValue,max(0,100*back/flicks.second)))}
            }else if now.t-flicks.judged>Self.settleWithin{notes.append("not counted: \(flicks.way.rawValue), kept moving")}
        }
        waiting.removeAll{calmFor>=$0.settleFor || now.t-$0.judged>Self.settleWithin}
        guard let done else{return nil}
        waiting=[]
        notes.append(String(format:"%@ twice, %.0f° and %.0f° out in %.0f ms",done.way.rawValue,done.first,done.second,1e3*(now.t-done.began)))
        for index in 0..<2{axes[index].used=index==done.axis ? max(axes[index].used,done.index):axes[index].count-1;axes[index].usedAt=now.t}
        return done.way
    }
    // The fastest the aim moved along an axis between two times, each step over at least speedSpan, from reads in that time.
    private func fastest(_ index:Int,_ from:Double,_ to:Double)->Double{
        var best=0.0,previous=history.firstIndex{$0.t>=from} ?? 0
        for (i,sample) in history.enumerated() where sample.t>=from && sample.t<=to{
            while previous+1<i && sample.t-history[previous+1].t>=Self.speedSpan{previous+=1}
            let dt=sample.t-history[previous].t
            if dt>=Self.speedSpan{best=max(best,abs(sample.aim[index]-history[previous].aim[index])/dt)}
        }
        return best
    }
    // The longest the aim stayed still along an axis (slower than stillSpeed, each step over at least speedSpan) within
    // `within` of a value, between two times, from reads in that time.
    private func still(_ index:Int,near value:Double,within:Double,from:Double,to:Double)->Double{
        var longest=0.0,previous=history.firstIndex{$0.t>=from} ?? 0,since:Double?
        for (i,sample) in history.enumerated() where sample.t>=from && sample.t<=to{
            while previous+1<i && sample.t-history[previous+1].t>=Self.speedSpan{previous+=1}
            let dt=sample.t-history[previous].t
            guard dt>=Self.speedSpan else{continue}
            if abs(sample.aim[index]-history[previous].aim[index])/dt<Self.stillSpeed && abs(sample.aim[index]-value)<=within{
                let from=since ?? history[previous].t;since=from;longest=max(longest,sample.t-from)
            }else{since=nil}
        }
        return longest
    }
    private mutating func forget(){history=[];axes=[Axis(),Axis()];waiting=[]}
}

// What a double flick does. Left and right press the Mac's own shortcuts to move a space (⌃← and ⌃→ unless changed in
// Keyboard Shortcuts › Mission Control), down opens Mission Control, and up starts Wispr Flow's hands-free dictation through
// its own link, or stops it on the next flick up. Up presses no keys, so nothing can reach the app in front. Returns what
// happened, for the log; `report` hears a moment later where the active space went, or why Wispr Flow didn't take the link.
enum FlickShortcut {
    // How a space shortcut's keys go out. The flickKeyMethod default picks one, and --post-space-shortcut tries one.
    // replay: the keys the first build sent, which moved the space on this Mac every time there was a space that way (7 of 7
    //   on 9 Nov; the left flicks that didn't were made on the leftmost space): the shortcut as Keyboard Shortcuts stores it,
    //   on the key alone, with the keypad and fn flags a real arrow carries, from the hardware's event state.
    // exact: the shortcut as the WindowServer holds it now (CGSGetSymbolicHotKeyValue, as Mac Mouse Fix, LinearMouse,
    //   WhichSpace and Amethyst read it), on the key down alone, from no event source.
    // keys: each modifier key goes down first and up last, around the key, as a keyboard does; session: the same, posted to
    //   the login session's events rather than the hardware's.
    // Every method ends with the shortcut's modifiers up, so none can stay held after it.
    struct Method{var name:String;var keys:Bool;var session:Bool;var live:Bool}
    static let methods=[Method(name:"replay",keys:false,session:false,live:false),Method(name:"exact",keys:false,session:false,live:true),
                        Method(name:"keys",keys:true,session:false,live:false),Method(name:"session",keys:true,session:true,live:false)]
    static var method:Method{let name=UserDefaults.standard.string(forKey:"flickKeyMethod");return methods.first{$0.name==name} ?? methods[0]}

    @discardableResult static func run(_ way:ClosedCaseFlick.Way,using method:Method=method,report:((String)->Void)?=nil)->String {
        switch way {
        case .left,.right:
            return moveSpace(right:way == .right,using:method,report:report)
        case .down:
            NSWorkspace.shared.openApplication(at:URL(fileURLWithPath:"/System/Applications/Mission Control.app"),configuration:NSWorkspace.OpenConfiguration())
            return "opened Mission Control"
        case .up:
            return toggleWisprDictation(report:report)
        }
    }

    // Presses the shortcut to move a space, or says why it pressed nothing. `report` then hears where the active space went:
    // it's looked at every 50 ms for 2 s, since here a switch lands 0.4 to 0.9 s after the keys. At the end of the row it says
    // there's no space that way, rather than blaming the keys.
    static func moveSpace(right:Bool,using method:Method,report:((String)->Void)?)->String{
        guard let (key,modifiers)=spaceShortcut(right:right,using:method) else{
            return "the shortcut to move a space \(right ? "right":"left") is off in Keyboard Shortcuts"
        }
        let before=spacePlace()
        press(key,flags:CGEventFlags(rawValue:modifiers),method:method)
        if let report{watchSpace(from:before,right:right,method:method,report:report)}
        return "pressed the shortcut to move a space \(right ? "right":"left"), \(method.name) method"+(before.map{", from \($0)"} ?? "")
    }
    // The shortcut moveSpace presses: its key and modifiers, or nil when it's off.
    static func spaceShortcut(right:Bool,using method:Method)->(CGKeyCode,UInt64)?{
        let usual=(right ? CGKeyCode(124):CGKeyCode(123),CGEventFlags.maskControl.rawValue)
        return method.live ? liveShortcut(right ? 81:79,usual:usual):systemShortcut(right ? "81":"79",usual:usual)
    }
    // A shortcut from Keyboard Shortcuts by its id: its key and modifiers, the usual one when never changed, or nil when off.
    private static func systemShortcut(_ id:String,usual:(CGKeyCode,UInt64))->(CGKeyCode,UInt64)?{
        shortcut(UserDefaults(suiteName:"com.apple.symbolichotkeys")?.dictionary(forKey:"AppleSymbolicHotKeys")?[id] as? [String:Any],usual:usual)
    }
    // Read as macOS reads it: "enabled" and the parameters may be numbers or strings, and a shortcut without a key is off.
    // Damaged text gives the usual shortcut, never key 0 (A).
    static func shortcut(_ entry:[String:Any]?,usual:(CGKeyCode,UInt64))->(CGKeyCode,UInt64)?{
        guard let entry else{return usual}
        func number(_ value:Any?)->Int?{(value as? NSNumber)?.intValue ?? (value as? String).flatMap{Int($0.trimmingCharacters(in:.whitespaces))}}
        if let enabled=entry["enabled"],let on=(enabled as? NSNumber)?.boolValue ?? (enabled as? NSString)?.boolValue,!on{return nil}
        guard let value=entry["value"] as? [String:Any],let parameters=value["parameters"] as? [Any],parameters.count==3,
              let key=number(parameters[1]),let modifiers=number(parameters[2]),modifiers>=0 else{return usual}
        guard key>=0,key<0xFFFF else{return nil}
        return (CGKeyCode(key),UInt64(modifiers))
    }
    // A shortcut as the WindowServer holds it now, by its id: nil when it's off or has no key, and the stored one where the
    // WindowServer's calls are missing or fail.
    private static func liveShortcut(_ id:UInt32,usual:(CGKeyCode,UInt64))->(CGKeyCode,UInt64)?{
        typealias Value=@convention(c)(UInt32,UnsafeMutablePointer<UInt16>?,UnsafeMutablePointer<UInt16>?,UnsafeMutablePointer<UInt32>?)->Int32
        typealias Enabled=@convention(c)(UInt32)->Bool
        guard let coreGraphics=dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics",RTLD_LAZY),
              let value=dlsym(coreGraphics,"CGSGetSymbolicHotKeyValue"),let enabled=dlsym(coreGraphics,"CGSIsSymbolicHotKeyEnabled") else{
            return systemShortcut(String(id),usual:usual)
        }
        guard unsafeBitCast(enabled,to:Enabled.self)(id) else{return nil}
        var character:UInt16=0,key:UInt16=0,modifiers:UInt32=0
        guard unsafeBitCast(value,to:Value.self)(id,&character,&key,&modifiers)==0 else{return systemShortcut(String(id),usual:usual)}
        // A cleared shortcut reads key 0xFFFF, and one never set reads key 0 with no character; either would press a stray key.
        guard key != 0xFFFF,key != 0 || character != 0xFFFF else{return nil}
        return (CGKeyCode(key),UInt64(modifiers))
    }
    // The modifier keys behind each flag, in the order a hand presses them.
    static let modifierKeys:[(key:CGKeyCode,flag:CGEventFlags)]=[(59,.maskControl),(58,.maskAlternate),(56,.maskShift),(55,.maskCommand),(63,.maskSecondaryFn)]
    // Keys that carry fn by themselves on a Mac keyboard, without the fn key held: the arrows (which carry the keypad flag
    // too), Help, Home, Page Up, Forward Delete, End, Page Down and F1–F20. On these, fn in a shortcut is the key's own flag.
    static func carriesFn(_ key:CGKeyCode)->Bool{
        (123...126).contains(key) || [114,115,116,117,119,121,122,120,99,118,96,97,98,100,101,109,103,111,105,107,113,106,64,79,80,90].contains(key)
    }
    // The events for a key pressed with modifiers by `method`: (key, down, flags, a modifier key's own event). `holding` is
    // what the system's state holds as they go out. They end with the shortcut's modifiers up and the hand's others kept.
    static func events(_ key:CGKeyCode,flags:CGEventFlags,method:Method,holding:CGEventFlags=[])->[(key:CGKeyCode,down:Bool,flags:CGEventFlags,modifier:Bool)]{
        var held=flags.intersection([.maskControl,.maskAlternate,.maskShift,.maskCommand,.maskSecondaryFn])
        if carriesFn(key){held.remove(.maskSecondaryFn)}
        // A keypad key carries the keypad flag, as stored with its shortcut.
        var keyFlags=held.union(flags.intersection(.maskNumericPad))
        if method.live{keyFlags=flags}
        else if carriesFn(key){keyFlags.insert(.maskSecondaryFn);if (123...126).contains(key){keyFlags.insert(.maskNumericPad)}}
        // fn is a modifier key on a keyboard too, so it goes down and up around its key whichever way the rest goes. The
        // modifier keys' own events keep what else the hand holds.
        // Caps Lock, when on, rides on the modifier keys' events as a keyboard sends it.
        let hand:CGEventFlags=[.maskControl,.maskAlternate,.maskShift,.maskCommand],lock=holding.intersection(.maskAlphaShift)
        let pressed=modifierKeys.filter{held.contains($0.flag) && (method.keys || $0.flag == .maskSecondaryFn)}
        var out:[(key:CGKeyCode,down:Bool,flags:CGEventFlags,modifier:Bool)]=[],now=holding.intersection(hand).subtracting(held).union(lock)
        for (code,flag) in pressed{now.insert(flag);out.append((code,true,now,true))}
        // The WindowServer's own posting (WhichSpace, Silica) lets the key up carry no flags.
        out.append((key,true,keyFlags,false));out.append((key,false,method.live ? []:keyFlags,false))
        for (code,flag) in pressed.reversed(){now.remove(flag);out.append((code,false,now,true))}
        // A key that carried a modifier without its modifier key can leave that modifier held in the system's state until a
        // real key clears it, and a held control would stop AirPointer's scrolling and ride along on its clicks. So each goes
        // up as a hand lifts it, the last pressed first, even when the system's state says it's held (that state may be one
        // such leftover), keeping the hand's other modifiers. fn stays: an arrow carries it unheld.
        var still=holding.union(keyFlags).intersection(hand).union(lock)
        for (code,flag) in modifierKeys.reversed() where hand.contains(flag) && keyFlags.contains(flag) && !pressed.contains(where:{$0.flag==flag}){
            still.remove(flag);out.append((code,false,still,true))
        }
        return out
    }
    private static func press(_ key:CGKeyCode,flags:CGEventFlags,method:Method){
        let source=method.live ? nil:CGEventSource(stateID:method.session ? .combinedSessionState:.hidSystemState)
        for step in events(key,flags:flags,method:method,holding:CGEventSource.flagsState(.hidSystemState)){
            guard let event=CGEvent(keyboardEventSource:source,virtualKey:step.key,keyDown:step.down) else{continue}
            if step.modifier{event.type = .flagsChanged}
            event.flags=step.flags
            event.post(tap:method.session ? .cgSessionEventTap:.cghidEventTap)
        }
    }

    // Where the active space sits in its display's row, in the order SkyLight lists them (Mission Control's order, as yabai
    // reads it), read only: index -1 when the row can't be read, nil without SkyLight's calls.
    struct SpacePlace:CustomStringConvertible{
        var space:UInt64,index:Int,count:Int
        var description:String{index<0 ? "space \(space)":"space \(space), \(index+1) of \(count)"}
    }
    static func spacePlace()->SpacePlace?{
        typealias Connection=@convention(c)()->Int32
        typealias Spaces=@convention(c)(Int32)->Unmanaged<CFArray>?
        guard let space=activeSpace() else{return nil}
        guard let skyLight=dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",RTLD_LAZY),
              let connection=dlsym(skyLight,"SLSMainConnectionID"),let copy=dlsym(skyLight,"SLSCopyManagedDisplaySpaces"),
              let displays=unsafeBitCast(copy,to:Spaces.self)(unsafeBitCast(connection,to:Connection.self)())?.takeRetainedValue() as? [[String:Any]] else{
            return SpacePlace(space:space,index:-1,count:0)
        }
        for display in displays{
            let row=(display["Spaces"] as? [[String:Any]] ?? []).compactMap{($0["id64"] as? NSNumber)?.uint64Value}
            if let index=row.firstIndex(of:space){return SpacePlace(space:space,index:index,count:row.count)}
        }
        return SpacePlace(space:space,index:-1,count:0)
    }
    // The active space, through SkyLight's private calls; nil where they're missing.
    static func activeSpace()->UInt64?{
        typealias Connection=@convention(c)()->Int32
        typealias Active=@convention(c)(Int32)->UInt64
        guard let skyLight=dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",RTLD_LAZY),
              let connection=dlsym(skyLight,"SLSMainConnectionID"),let active=dlsym(skyLight,"SLSGetActiveSpace") else{return nil}
        return unsafeBitCast(active,to:Active.self)(unsafeBitCast(connection,to:Connection.self)())
    }
    // Looks at the active space every 50 ms for 2 s after the keys and reports where it went, on the main queue. A press
    // while an earlier one is still watched takes that watch over, and its report gives where the presses took the space.
    private static var watching:(id:Int,from:SpacePlace,presses:Int)?,watches=0
    private static func watchSpace(from before:SpacePlace?,right:Bool,method:Method,report:@escaping (String)->Void){
        guard let before else{report("couldn't read the active space, so whether it moved is unknown");return}
        watches+=1
        let id=watches,from=watching?.from ?? before,presses=(watching?.presses ?? 0)+1
        watching=(id,from,presses)
        let start=Date(),side=right ? "right":"left"
        func look(){
            guard watching?.id==id else{return}
            let waited=Date().timeIntervalSince(start)
            // SkyLight reads space 0 when it can't tell.
            if presses==1,let now=activeSpace(),now != 0,now != before.space{
                watching=nil
                let after=spacePlace() ?? SpacePlace(space:now,index:-1,count:0)
                let wrong=before.index>=0 && after.index>=0 && (right ? after.index<before.index:after.index>before.index)
                report(String(format:"the space moved %@ in %.2f s, %@ to %@",wrong ? "the wrong way":side,waited,before.description,after.description))
                return
            }
            guard waited>=2 else{DispatchQueue.main.asyncAfter(deadline:.now()+0.05,execute:look);return}
            watching=nil
            if presses>1{
                let after=activeSpace().flatMap{now in now==0 ? nil:now==from.space ? from:spacePlace() ?? SpacePlace(space:now,index:-1,count:0)}
                report("\(presses) presses in a row took the space from \(from) to \(after.map{"\($0)"} ?? "an unknown space")")
                return
            }
            let end=before.index>=0 && (right ? before.index==before.count-1:before.index==0)
            report(end ? "the space stayed: \(before) is the \(right ? "rightmost":"leftmost"), so there's no space to the \(side)"
                       :"the space stayed on \(before) for 2 s, so macOS ignored the keys from the \(method.name) method")
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.05,execute:look)
    }

    // Up: Wispr Flow's hands-free dictation through its own links, wispr-flow://start-hands-free and stop-hands-free, the ones
    // Raycast's Wispr Flow extension opens (Wispr doesn't document them). A flick up starts dictating; the next one, while
    // Wispr Flow still runs and within 20 minutes, its longest hands-free session, stops it so Wispr Flow types what was said.
    // After dictation stopped another way, that next flick only catches up. The link goes to Wispr Flow itself, by its bundle
    // id, opening it if it isn't running, without bringing it forward. Without Wispr Flow, or with one that doesn't claim
    // wispr-flow:// links, nothing is sent and the log says why.
    static let wisprFlow="com.electron.wispr-flow"
    private static var dictatingSince:Date?
    static func toggleWisprDictation(report:((String)->Void)?=nil)->String{
        guard let app=NSWorkspace.shared.urlForApplication(withBundleIdentifier:wisprFlow) else{return "Wispr Flow isn't installed, so nothing was sent"}
        guard takesWisprLinks(Bundle(url:app)?.infoDictionary) else{return "this Wispr Flow doesn't take wispr-flow:// links, so nothing was sent"}
        let running=NSWorkspace.shared.runningApplications.contains{$0.bundleIdentifier==wisprFlow},now=Date()
        let address=wisprLink(running:running,startedAt:dictatingSince,now:now),stopping=address.hasSuffix("stop-hands-free")
        guard let link=URL(string:address) else{return "Wispr Flow's link didn't parse"}
        let previous=dictatingSince,set:Date?=stopping ? nil:now
        dictatingSince=set
        let configuration=NSWorkspace.OpenConfiguration()
        configuration.activates=false
        NSWorkspace.shared.open([link],withApplicationAt:app,configuration:configuration){_,error in
            guard let error else{return}
            // A link Wispr Flow didn't take changed nothing, so the next flick up sends the same one again.
            DispatchQueue.main.async{
                if dictatingSince==set{dictatingSince=previous}
                report?("Wispr Flow didn't take the link: \(error.localizedDescription)")
            }
        }
        return stopping ? "asked Wispr Flow to stop dictating":running ? "asked Wispr Flow to start dictating":"opened Wispr Flow to start dictating"
    }
    // Which link a flick up opens: stop while Wispr Flow runs and a flick started dictating less than 20 minutes ago, else start.
    static func wisprLink(running:Bool,startedAt:Date?,now:Date)->String{
        running && startedAt.map{now.timeIntervalSince($0)<20*60} == true ? "wispr-flow://stop-hands-free":"wispr-flow://start-hands-free"
    }
    // Whether an app's Info.plist claims wispr-flow:// links.
    static func takesWisprLinks(_ info:[String:Any]?)->Bool{
        (info?["CFBundleURLTypes"] as? [[String:Any]] ?? []).contains{($0["CFBundleURLSchemes"] as? [String] ?? []).contains{$0.lowercased()=="wispr-flow"}}
    }
}

// For trying a way to move a space, launched as its own copy so it has AirPointer's Accessibility permission:
//   open -n -g -W AirPointer.app --args --post-space-shortcut left|right [replay|exact|keys|session]
// Posts once, waits up to 2.5 s for the active space to change, and adds each line to
// ~/Library/Application Support/AirPointer/space-trials.log, since open shows none of the copy's output. Exits 0 when the
// space moved, 1 when it didn't, 2 for what it refuses. It only ever presses ⌃← or ⌃→, so no other program can use it to
// press keys of its choosing with AirPointer's permission.
func runSpaceShortcutPost(_ arguments:[String])->Int32{
    let folder=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/AirPointer",isDirectory:true)
    let trials=folder.appendingPathComponent("space-trials.log")
    let clock=DateFormatter();clock.locale=Locale(identifier:"en_US_POSIX");clock.dateFormat="yyyy-MM-dd HH:mm:ss.SSS"
    func write(_ line:String){
        print(line)
        let entry=Data("\(clock.string(from:Date())) \(line)\n".utf8)
        try? FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        if let file=try? FileHandle(forWritingTo:trials){_=try? file.seekToEnd();try? file.write(contentsOf:entry);try? file.close()}
        else{try? entry.write(to:trials)}
    }
    let way=arguments.first.flatMap{ClosedCaseFlick.Way(rawValue:$0)},name=arguments.dropFirst().first
    guard let way,way == .left || way == .right,let method=name.map({name in FlickShortcut.methods.first{$0.name==name}}) ?? FlickShortcut.method else{
        write("refused \(arguments): use left or right, then \(FlickShortcut.methods.map(\.name).joined(separator:", "))")
        return 2
    }
    func note(_ line:String){write("\(way.rawValue) \(method.name): \(line)")}
    let arrow:CGKeyCode=way == .right ? 124:123
    if let (key,modifiers)=FlickShortcut.spaceShortcut(right:way == .right,using:method),
       key != arrow || CGEventFlags(rawValue:modifiers).intersection([.maskControl,.maskAlternate,.maskShift,.maskCommand]) != .maskControl{
        note("refused: the shortcut to move a space \(way.rawValue) is key \(key) with modifiers \(String(modifiers,radix:16)), and a trial only presses ⌃\(way == .right ? "→":"←")")
        return 2
    }
    note("Accessibility \(AXIsProcessTrusted() ? "on":"off"), posting events \(CGPreflightPostEventAccess() ? "allowed":"not allowed"), secure input \(secureInputHolder().map{"held by pid \($0)"} ?? "off")")
    var moved:Bool?
    let pressed=FlickShortcut.run(way,using:method){result in note(result);moved=result.hasPrefix("the space moved")}
    note(pressed)
    guard pressed.hasPrefix("pressed") else{return 1}
    let deadline=Date().addingTimeInterval(2.5)
    while moved==nil,Date()<deadline{RunLoop.main.run(until:Date().addingTimeInterval(0.05))}
    return moved==true ? 0:1
}
// Which process holds Secure Event Input, if one does: the login session's kCGSSessionSecureInputPID, as `ioreg -l` shows it.
// Read only, for the trial log.
func secureInputHolder()->Int32?{
    let root=IORegistryGetRootEntry(kIOMainPortDefault)
    defer{IOObjectRelease(root)}
    let users=IORegistryEntryCreateCFProperty(root,"IOConsoleUsers" as CFString,kCFAllocatorDefault,0)?.takeRetainedValue() as? [[String:Any]]
    return users?.lazy.compactMap{($0["kCGSSessionSecureInputPID"] as? NSNumber)?.int32Value}.first
}

// Recorded flicks for the flick check (Tests/FlickFixtures.csv): segment,seconds,twist,across,up per motion read.
func loadClosedCaseFlickFixtures(_ url:URL) throws -> [(name:String,rows:[[Double]])] {
    var segments:[(name:String,rows:[[Double]])]=[]
    for line in try String(contentsOf:url,encoding:.utf8).split(separator:"\n") where !line.hasPrefix("#") {
        let fields=line.split(separator:",")
        let values=fields.dropFirst().compactMap{Double($0)}
        guard fields.count==5,values.count==4 else{throw LessonError.message("Invalid flick fixture row.")}
        let name=String(fields[0])
        if segments.last?.name==name{segments[segments.count-1].rows.append(values)}else{segments.append((name,[values]))}
    }
    return segments
}

func runClosedCaseFlickChecks(fixtures:URL?) throws {
    typealias Flick=ClosedCaseFlick
    // Synthetic motion at `rate` in batches, with a held case's tremor (0.3° at 9 Hz on aim and twist). `shape` gives the
    // aim and twist at each time. Returns the ways that ran, with their times.
    func run(_ seconds:Double,rate:Double=100,batch:Int=1,allowed:(Double)->Bool={_ in true},
             _ shape:(Double)->(SIMD2<Double>,Double))->[(t:Double,way:Flick.Way)]{
        var flick=Flick(),out:[(t:Double,way:Flick.Way)]=[]
        let times=(0..<Int((seconds*rate).rounded())).map{Double($0)/rate}
        for index in stride(from:batch-1,to:times.count,by:batch){
            let t=times[index],(aim,twist)=shape(t),wobble=0.3*sin(2 * .pi*9*t)
            if let way=flick.feed(at:t,twist:twist+wobble,aim:aim+SIMD2(wobble,-wobble)*0.7,allowed:allowed(t)){out.append((t,way))}
        }
        return out
    }
    // Out and back once from `from`: out to `size` over `out` s, back over `back` s (as long unless given).
    func bump(_ t:Double,from:Double,out:Double,back:Double?=nil,size:Double)->Double{
        let back=back ?? out,x=t-from
        guard x>0,x<out+back else{return 0}
        return x<out ? size*(1-cos(.pi*x/out))/2:size*(1+cos(.pi*(x-out)/back))/2
    }
    // Two flicks along `way` (degrees per axis) from 1 s, the second `gap` s after the first is back; the case twists
    // `twist` times as far as it aims.
    func double(_ way:SIMD2<Double>,size:Double=14,out:Double=0.12,back:Double?=nil,gap:Double=0.1,second:Double?=nil,twist:Double=0)->(Double)->(SIMD2<Double>,Double){
        let back=back ?? out
        return {t in
            let a=bump(t,from:1,out:out,back:back,size:size)+bump(t,from:1+out+back+gap,out:out,back:back,size:second ?? size)
            return (way*a,twist*a)
        }
    }
    // A smooth move by `size` from `from` over `over` s, staying there.
    func move(_ t:Double,from:Double,over:Double,size:Double)->Double{
        let s=min(1,max(0,(t-from)/over));return size*s*s*s*(10-15*s+6*s*s)
    }
    let ways:[(Flick.Way,SIMD2<Double>)]=[(.right,SIMD2(1,0)),(.left,SIMD2(-1,0)),(.up,SIMD2(0,1)),(.down,SIMD2(0,-1))]
    for (way,v) in ways{
        // Sizes, speeds and pauses, then flicks as a wrist makes them: out fast, back slower, turning and drifting across.
        var shapes:[(String,(Double)->(SIMD2<Double>,Double))]=[(12,0.1,0.05),(14,0.12,0.1),(20,0.2,0.15),(30,0.25,0.0),(12,0.08,0.15)].map{size,out,gap in
            ("\(Int(size))° flicks out and back over \(out*2) s each, \(gap) s apart",double(v,size:size,out:out,gap:gap))
        }
        shapes.append(("18° flicks out in 0.1 s and back in 0.25 s, turning 0.8 as far and aiming 0.4 as far across",{t in
            let (aim,twist)=double(v,size:18,out:0.1,back:0.25,gap:0.05,twist:0.8)(t);return (aim+SIMD2(v.y,v.x)*0.4*(aim.x+aim.y)*(v.x+v.y),twist)
        }))
        shapes.append(("16° flicks coming back over 0.45 s",double(v,size:16,out:0.1,back:0.45,gap:0.05)))
        for (name,shape) in shapes{
            let found=run(5,shape)
            guard found.map(\.way)==[way] else{
                throw LessonError.message("Two \(way.rawValue) \(name) must run \(way.rawValue) once, not \(found.map(\.way.rawValue)).")
            }
        }
    }
    // The same at 50 to 200 Hz, in batches.
    for (rate,batch) in [(50.0,1),(100,4),(200,1),(200,8)]{
        guard run(4,rate:rate,batch:batch,double(SIMD2(1,0))).map(\.way)==[.right] else{
            throw LessonError.message("A double flick must count at \(rate) Hz in batches of \(batch).")
        }
    }
    // The way that runs is the one the hand came back from. A small wind-up the other way first still runs the flicks' way.
    // After a quick aim to the right and a pause, two flicks to the left run left, not right.
    let windUp=run(5){t in (SIMD2(-5*min(1,max(0,(t-0.9)/0.08))+bump(t,from:1,out:0.12,size:14)+bump(t,from:1.34,out:0.12,size:14),0),0)}
    let aimThenFlicks=run(5){t in (SIMD2(move(t,from:0.8,over:0.2,size:20)-bump(t,from:1.15,out:0.12,size:14)-bump(t,from:1.49,out:0.12,size:14),0),0)}
    guard windUp.map(\.way)==[.right],aimThenFlicks.map(\.way)==[.left] else{
        throw LessonError.message("Flicks after a wind-up or a quick aim must run their own way, not \(windUp.map(\.way.rawValue)) and \(aimThenFlicks.map(\.way.rawValue)).")
    }
    // Flicks from a rest the hand reached moving the same way: after aiming or drifting that way, and back from a double
    // flick the other way, which is how a hand goes to a space and comes back.
    func twoFlicks(_ t:Double,from:Double,size:Double=14)->Double{bump(t,from:from,out:0.12,size:size)+bump(t,from:from+0.34,out:0.12,size:size)}
    let fromRest:[(String,[Flick.Way],Double,(Double)->SIMD2<Double>)]=[
        ("an 8° aim to the left, a 0.3 s rest, then two left flicks",[.left],4,{t in SIMD2(-move(t,from:0.7,over:0.3,size:8)-twoFlicks(t,from:1.3),0)}),
        ("a 15° aim to the right, a 0.5 s rest, then two 18° right flicks",[.right],5,{t in SIMD2(move(t,from:0.5,over:0.3,size:15)+twoFlicks(t,from:1.3,size:18),0)}),
        ("a 2° drift to the right, a 0.3 s rest, then two right flicks",[.right],4,{t in SIMD2(move(t,from:0.5,over:0.4,size:2)+twoFlicks(t,from:1.2),0)}),
        ("two right flicks, a 1 s rest, then two left flicks",[.right,.left],6,{t in SIMD2(twoFlicks(t,from:1)-twoFlicks(t,from:2.68),0)}),
        ("two right flicks, a 3 s rest, then two left flicks",[.right,.left],8,{t in SIMD2(twoFlicks(t,from:1)-twoFlicks(t,from:4.68),0)}),
        ("two up flicks, a 1 s rest, then two down flicks",[.up,.down],6,{t in SIMD2(0,twoFlicks(t,from:1)-twoFlicks(t,from:2.68))}),
        ("two right flicks, the hand drifting left at 6°/s for 0.5 s from where they came back, then two left flicks",[.right,.left],5,
         {t in SIMD2(twoFlicks(t,from:1)-6*min(0.5,max(0,t-1.58))-twoFlicks(t,from:2.08),0)}),
    ]
    for (name,expected,seconds,shape) in fromRest{
        let found=run(seconds){t in (shape(t),0)}
        guard found.map(\.way)==expected else{
            throw LessonError.message("\(name.prefix(1).uppercased()+name.dropFirst()) must run \(expected.map(\.rawValue)), not \(found.map(\.way.rawValue)).")
        }
    }
    // Not flicks: one, two different ways, too small, too slow, too far apart, aimed across, unequal, with a twist, sweeps,
    // still, and swinging the case to and fro.
    let one=run(4){t in (SIMD2(bump(t,from:1,out:0.12,size:14),0),0)}
    let twoWays=run(4){t in (SIMD2(bump(t,from:1,out:0.12,size:14)-bump(t,from:1.34,out:0.12,size:14),0),0)}
    let crossed=run(4){t in (SIMD2(bump(t,from:1,out:0.12,size:14),0)+SIMD2(0,bump(t,from:1.34,out:0.12,size:14)),0)}
    let small=run(4,double(SIMD2(1,0),size:8,out:0.08)),slow=run(5,double(SIMD2(1,0),size:16,out:0.4)),apart=run(5,double(SIMD2(1,0),gap:0.6))
    let diagonal=run(4,double(SIMD2(0.75,0.75))),unequal=run(4,double(SIMD2(1,0),size:11,second:25))
    let twistedToo=run(4,double(SIMD2(1,0),twist:2))
    let sweeps=run(6){t in (SIMD2(12*sin(2 * .pi*0.5*t),6*sin(2 * .pi*0.3*t)),0)},still=run(3){_ in (.zero,0)}
    let toAndFro=run(6){t in (SIMD2(t>1 && t<4 ? 15*sin(2 * .pi*2.5*(t-1)):0,0),0)}
    // Short swings that stop, and swings held still at one end, as a hand looking for the pointer or waving makes them, each
    // started at 45 points of the tremor's phase. Most never run. Swinging ±10° at 1.5 Hz and ±15° at 1.3 Hz sometimes
    // does, since a swing that starts at one end is two flicks by its shape; `most` bounds how often.
    let swingShapes:[(size:Double,rate:Double,seconds:Double,most:Int)]=[(15,2.5,1.2,0),(15,2.0,1.0,0),(6,2.0,3.0,0),(25,3.5,0.857,0),(15,1.3,3.0,2),(6,2.0,1.5,0),(10,1.5,2.0,12)]
    var swings:[(String,[(t:Double,way:Flick.Way)])]=[]
    for (size,rate,seconds,most) in swingShapes{
        var runs=0,first:[(t:Double,way:Flick.Way)]=[]
        for begin in stride(from:1.0,to:1.9,by:0.02){
            let found=run(begin+seconds+2){t in
                let across:Double=t>begin && t<begin+seconds ? size*sin(2 * .pi*rate*(t-begin)):0
                return (SIMD2(across,0),0)
            }
            if !found.isEmpty{runs+=1;if first.isEmpty{first=found}}
        }
        
        if runs>most{swings.append((String(format:"swinging the case ±%.0f° at %.1f Hz for %.1f s, from %d of 45 starts (at most %d)",size,rate,seconds,runs,most),first))}
    }
    for stop in stride(from:1.5,through:3.3,by:0.2){
        let found=run(6){t in
            let across:Double=t>1 ? 15*sin(2 * .pi*2.5*(min(t,stop)-1)):0
            return (SIMD2(across,0),0)
        }
        swings.append((String(format:"swinging the case ±15° at 2.5 Hz and holding it at %.1f s",stop),found))
    }
    for (name,found) in swings+[("one flick",one),("two ways",twoWays),("left then up",crossed),("small flicks",small),("slow flicks",slow),
                         ("flicks far apart",apart),("diagonal flicks",diagonal),("a small and a big flick",unequal),("flicks with a twist",twistedToo),
                         ("slow sweeps",sweeps),("a still case",still),("swinging the case to and fro",toAndFro)]{
        guard found.isEmpty else{throw LessonError.message("\(name.prefix(1).uppercased()+name.dropFirst()) must not run anything, not \(found.map(\.way.rawValue)).")}
    }
    // Like run(), returning the notes too; a shape may skip a read (nil) to make a drop, and each read can come `repeats` times.
    func runNoted(_ seconds:Double,repeats:Int=1,allowed:(Double)->Bool={_ in true},_ shape:(Double)->(SIMD2<Double>,Double)?)->(ran:[Flick.Way],notes:[String]){
        var flick=Flick(),ran:[Flick.Way]=[],notes:[String]=[]
        for index in 0..<Int((seconds*100).rounded()){
            let t=Double(index)/100,wobble=0.3*sin(2 * .pi*9*t)
            guard let (aim,twist)=shape(t) else{continue}
            for _ in 0..<repeats{
                if let way=flick.feed(at:t,twist:twist+wobble,aim:aim+SIMD2(wobble,-wobble)*0.7,allowed:allowed(t)){ran.append(way)}
                notes+=flick.notes;flick.notes=[]
            }
        }
        return (ran,notes)
    }
    // Smooth moves along the across axis as (start, seconds, degrees), and a move at a constant speed.
    func across(_ list:[(Double,Double,Double)])->(Double)->(SIMD2<Double>,Double)?{{t in (SIMD2(list.reduce(0){$0+move(t,from:$1.0,over:$1.1,size:$1.2)},0),0)}}
    func ramp(_ t:Double,from:Double,over:Double,size:Double)->Double{size*min(1,max(0,(t-from)/over))}
    let aDouble=double(SIMD2(1,0))
    // Each of these breaks one limit (the note says which), by 20 to 40 percent, so a limit that stops working shows here
    // even when another limit would also refuse the check's cases above.
    let refused:[(String,(Double)->(SIMD2<Double>,Double)?,String)]=[
        ("slow flicks",double(SIMD2(1,0),size:16,out:0.4),"went out slowly"),
        ("a quick flick and a second going out over 0.4 s",{t in (SIMD2(bump(t,from:1,out:0.12,size:16)+bump(t,from:1.34,out:0.4,back:0.12,size:16),0),0)},"went out slowly"),
        ("flicks 0.35 s apart",double(SIMD2(1,0),gap:0.35),"paused too long"),
        ("diagonal flicks",double(SIMD2(0.75,0.75)),"across"),
        ("a first flick that also aims 12° up and stays there",{t in let (a,_)=aDouble(t);return (a+SIMD2(0,move(t,from:1,over:0.12,size:12)),0)},"across"),
        ("a small and a big flick",double(SIMD2(1,0),size:11,second:25),"° and 25°"),
        ("flicks with a twist",double(SIMD2(1,0),twist:2),"twisted"),
        ("swinging the case to and fro",{t in (SIMD2(t>1 && t<4 ? 15*sin(2 * .pi*2.5*(t-1)):0,0),0)},"swung into it without"),
        ("out, half way back and out again",across([(1,0.12,14),(1.17,0.12,-7),(1.34,0.12,14),(1.51,0.12,-14)]),"didn't come back between the flicks"),
        ("coming back 10° past the start between the flicks",across([(1,0.12,14),(1.17,0.12,-24),(1.34,0.12,14),(1.51,0.12,-14)]),"past where it started"),
        ("22° flicks taking 0.42 s each way",across([(1,0.42,22),(1.48,0.42,-22),(1.96,0.42,22),(2.44,0.42,-22)]),"too slow altogether"),
        ("a first flick creeping back its last 4° over 0.6 s",{t in (SIMD2(move(t,from:1,over:0.12,size:14)-move(t,from:1.12,over:0.1,size:10)-ramp(t,from:1.22,over:0.6,size:4)+bump(t,from:1.87,out:0.12,size:14),0),0)},"came back too slowly"),
        ("a second flick creeping out 0.4 s before it snaps out",{t in (SIMD2(bump(t,from:1,out:0.12,size:14)+move(t,from:1.34,over:0.04,size:3)+move(t,from:1.38,over:0.4,size:3)+move(t,from:1.78,over:0.06,size:8)-move(t,from:1.9,over:0.12,size:14),0),0)},"went out too slowly"),
        ("two flicks, then aiming on 20° the same way",across([(1,0.12,14),(1.17,0.12,-14),(1.34,0.12,14),(1.51,0.08,-9),(1.59,0.15,20)]),"settled only"),
        ("two flicks, settling a third of the way back",across([(1,0.12,14),(1.17,0.12,-14),(1.34,0.12,14),(1.51,0.08,-8.4),(1.59,0.1,4.2)]),"settled only"),
        ("two flicks, then moving up at 45°/s for 1.2 s",{t in let (a,_)=aDouble(t);return (a+SIMD2(0,ramp(t,from:1.55,over:1.2,size:54)),0)},"kept moving"),
    ]
    for (name,shape,why) in refused{
        let (ran,notes)=runNoted(5,shape)
        guard ran.isEmpty,notes.contains(where:{$0.contains(why)}) else{
            throw LessonError.message("\(name.prefix(1).uppercased()+name.dropFirst()) must not run, refused as \"\(why)\"; it ran \(ran.map(\.rawValue)), notes \(notes).")
        }
    }
    let apartNotes=runNoted(5,double(SIMD2(1,0),gap:0.6)).notes
    guard apartNotes.count==1 else{throw LessonError.message("A refused double flick must be noted once, not \(apartNotes.count) times: \(apartNotes).")}
    // Each flick must reach `reach`; flicks as alike as `alike` allows, the slowest the limits allow, a case held turned, a slow
    // aim into the flicks, reads repeated at the same time, a non-finite read and a 0.15 s drop still run once; a 0.3 s drop
    // or not being allowed between the flicks forgets them, and one more flick after a double flick ran runs nothing more.
    let once:[(String,[Flick.Way],(ran:[Flick.Way],notes:[String]))]=[
        ("a 14° and an 8° flick",[],runNoted(4,double(SIMD2(1,0),size:14,second:8))),
        ("an 8° and a 14° flick",[],runNoted(4,double(SIMD2(1,0),size:8,second:14))),
        ("a 12° and a 20° flick",[.right],runNoted(4,double(SIMD2(1,0),size:12,second:20))),
        ("two 20° flicks out in 0.25 s, back in 0.4 s, 0.1 s apart",[.right],runNoted(5,double(SIMD2(1,0),size:20,out:0.25,back:0.4,gap:0.1))),
        ("flicks with the case held turned 20°",[.right],runNoted(4){t in let (a,_)=aDouble(t);return (a,20)}),
        ("a slow 10° aim straight into two flicks",[.right],runNoted(5){t in (SIMD2(-move(t,from:0.6,over:0.4,size:10)+bump(t,from:0.97,out:0.12,size:14)+bump(t,from:1.31,out:0.12,size:14),0),0)}),
        ("a double flick with every read twice at the same time",[.right],runNoted(4,repeats:2,aDouble)),
        ("a double flick after a NaN read",[.right],runNoted(4){t in t==0.5 ? (SIMD2(.nan,0),0):aDouble(t)}),
        ("a double flick with a 0.15 s drop in the first return",[.right],runNoted(4){t in t>1.15 && t<1.3 ? nil:aDouble(t)}),
        ("a double flick and a 0.3 s drop before the hand settles",[],runNoted(4){t in t>1.53 && t<1.85 ? nil:aDouble(t)}),
        ("flicks with 0.1 s not allowed between them",[],runNoted(4,allowed:{t in !(t>1.25 && t<1.35)},aDouble)),
        ("a double flick 0.15 s apart and one more flick right after it ran",[.right],runNoted(5){t in (SIMD2(bump(t,from:1,out:0.12,size:14)+bump(t,from:1.39,out:0.12,size:14)+bump(t,from:1.79,out:0.12,size:14),0),0)}),
    ]
    for (name,expected,found) in once where found.ran != expected{
        throw LessonError.message("\(name.prefix(1).uppercased()+name.dropFirst()) must run \(expected.map(\.rawValue)), not \(found.ran.map(\.rawValue)) (notes \(found.notes)).")
    }
    // Rules the cases above don't pin, each by a case that fails without it (found by mutating one rule at a time).
    // Refused for their own reason: going out slower than half the way back, holding at the first far point, and aiming
    // across further than the smaller flick allows though the bigger would.
    let refusedToo:[(String,(Double)->(SIMD2<Double>,Double)?,String)]=[
        ("flicks going out over 0.2 s and snapping back in 0.06 s",double(SIMD2(1,0),size:14,out:0.2,back:0.06),"came back faster than it went out"),
        ("flicks holding 0.35 s at the first far point",across([(1,0.12,14),(1.47,0.12,-14),(1.69,0.12,14),(1.81,0.12,-14)]),"paused too long"),
        ("a 12° and a 20° flick aiming 12° up as they go",{t in (SIMD2(bump(t,from:1,out:0.12,size:12)+bump(t,from:1.34,out:0.12,size:20),move(t,from:1,over:0.5,size:12)),0)},"across"),
    ]
    for (name,shape,why) in refusedToo{
        let (ran,notes)=runNoted(5,shape)
        guard ran.isEmpty,notes.contains(where:{$0.contains(why)}) else{
            throw LessonError.message("\(name.prefix(1).uppercased()+name.dropFirst()) must not run, refused as \"\(why)\"; it ran \(ran.map(\.rawValue)), notes \(notes).")
        }
    }
    // Swinging to and fro is refused by both swing rules, each named.
    let swingNotes=runNoted(6){t in (SIMD2(t>1 && t<4 ? 15*sin(2 * .pi*2.5*(t-1)):0,0),0)}.notes
    guard swingNotes.contains(where:{$0.contains("swung into it without a pause")}),swingNotes.contains(where:{$0.contains("swung into it without stopping")}) else{
        throw LessonError.message("Swinging the case to and fro must be refused by both swing rules, not \(swingNotes).")
    }
    // Run once, their way: the twist limit is a share of the bigger flick; a hand that drifted on after aiming flicks from
    // where it calmed; a 0.3 s rest is enough to turn back; the latest double flick that settles runs, and only it; a swung
    // double waits for the hand to settle longer, also when it is one of the first turns; a base swung into and then rested
    // at needs no longer settle, nor does a double flick from where one that ran came back to; a short stop inside a flick
    // doesn't hide it.
    let onceToo:[(String,[Flick.Way],(ran:[Flick.Way],notes:[String]))]=[
        ("a 12° and a 20° flick turning 15°",[.right],runNoted(4,double(SIMD2(1,0),size:12,second:20,twist:0.75))),
        ("an 8° aim to the left drifting on at 4°/s for 0.4 s, then two left flicks",[.left],runNoted(4){t in (SIMD2(-move(t,from:0.7,over:0.3,size:8)-ramp(t,from:1.0,over:0.4,size:1.6)-twoFlicks(t,from:1.4),0),0)}),
        ("two right flicks, a 0.3 s rest, then two left flicks",[.right,.left],runNoted(5){t in (SIMD2(twoFlicks(t,from:1)-twoFlicks(t,from:1.88),0),0)}),
        ("a right double flick and then at once an up double flick",[.up],runNoted(5){t in (SIMD2(twoFlicks(t,from:1),twoFlicks(t,from:1.6)),0)}),
        ("a quick 20° aim to the right, a 0.2 s rest, two left flicks, then aiming on 0.15 s after",[.left],runNoted(5){t in (SIMD2(move(t,from:0.8,over:0.2,size:20)-twoFlicks(t,from:1.2)+move(t,from:1.93,over:0.3,size:15),0),0)}),
        ("two right double flicks 0.15 s apart, then aiming on 0.15 s after",[.right,.right],runNoted(6){t in (SIMD2(twoFlicks(t,from:1)+twoFlicks(t,from:1.73)+move(t,from:2.46,over:0.3,size:15),0),0)}),
        ("a triple flick 0.05 s apart",[.right],runNoted(5){t in (SIMD2(bump(t,from:1,out:0.12,size:14)+bump(t,from:1.29,out:0.12,size:14)+bump(t,from:1.58,out:0.12,size:14),0),0)}),
        ("three 16° right flicks out in 0.2 s, holding 0.08 s, back in 0.3 s",[.right],runNoted(5,across([(1,0.2,16),(1.28,0.3,-16),(1.58,0.2,16),(1.86,0.3,-16),(2.16,0.2,16),(2.44,0.3,-16)]))),
        ("a right double flick whose first return stops 0.2 s at 5°",[.right],runNoted(5,across([(1.3,0.12,14),(1.42,0.08,-9),(1.7,0.06,-5),(1.8,0.12,14),(1.92,0.12,-14)]))),
    ]
    for (name,expected,found) in onceToo where found.ran != expected{
        throw LessonError.message("\(name.prefix(1).uppercased()+name.dropFirst()) must run \(expected.map(\.rawValue)), not \(found.ran.map(\.rawValue)) (notes \(found.notes)).")
    }
    // Time going back further than maximumGap starts over, and a read sent again at the same time but not allowed forgets
    // the flicks, as the comments in feed() say.
    var jumped=Flick(),jumpedRan:[Flick.Way]=[],repeated=Flick(),repeatedRan:[Flick.Way]=[]
    for index in 0..<400{
        let t=Double(index)/100,wobble=0.3*sin(2 * .pi*9*t),(aim,twist)=aDouble(t),moved=aim+SIMD2(wobble,-wobble)*0.7
        if let way=jumped.feed(at:t<0.6 ? t:t-1,twist:twist+wobble,aim:moved,allowed:true){jumpedRan.append(way)}
        if let way=repeated.feed(at:t,twist:twist+wobble,aim:moved,allowed:true){repeatedRan.append(way)}
        if index==130,let way=repeated.feed(at:t,twist:twist+wobble,aim:moved,allowed:false){repeatedRan.append(way)}
    }
    guard jumpedRan==[.right] else{
        throw LessonError.message("A double flick after the clock went back 1 s must run right, not \(jumpedRan.map(\.rawValue)).")
    }
    guard repeatedRan.isEmpty else{
        throw LessonError.message("A double flick with a read sent again at the same time, not allowed, must run nothing, not \(repeatedRan.map(\.rawValue)).")
    }
    // A slow part in an otherwise quick double flick is refused for it: each speed is measured from reads in its own part.
    let slowParts:[(String,(Double)->(SIMD2<Double>,Double)?,String)]=[
        ("a second flick coming back at 25°/s",{t in (SIMD2(bump(t,from:1,out:0.12,size:14)+move(t,from:1.34,over:0.12,size:14)-ramp(t,from:1.5,over:14/25,size:14),0),0)},"came back slowly"),
        ("a quick first flick and a second going out over 0.4 s",{t in (SIMD2(bump(t,from:1,out:0.08,size:16)+bump(t,from:1.21,out:0.4,back:0.12,size:16),0),0)},"went out slowly"),
    ]
    for (name,shape,why) in slowParts{
        let (ran,notes)=runNoted(5,shape)
        guard ran.isEmpty,notes.contains(where:{$0.contains(why)}) else{
            throw LessonError.message("\(name.prefix(1).uppercased()+name.dropFirst()) must not run, refused as \"\(why)\"; it ran \(ran.map(\.rawValue)), notes \(notes).")
        }
    }
    // Moving straight into flicks reads as one big flick and a small one, and flicks don't run while not allowed.
    let moving=run(4){t in (SIMD2(30*min(1,max(0,t-0.6))+bump(t,from:1.6,out:0.12,size:14)+bump(t,from:1.94,out:0.12,size:14),0),0)}
    guard moving.isEmpty,run(4,allowed:{_ in false},double(SIMD2(1,0))).isEmpty else{
        throw LessonError.message("Moving straight into flicks, or flicks while not allowed, must not run anything.")
    }
    // A triple flick runs once; a second double flick after the hand settles runs again.
    let triple=run(5){t in (SIMD2(bump(t,from:1,out:0.12,size:14)+bump(t,from:1.34,out:0.12,size:14)+bump(t,from:1.68,out:0.12,size:14),0),0)}
    let twice=run(6){t in (SIMD2(bump(t,from:1,out:0.12,size:14)+bump(t,from:1.34,out:0.12,size:14)+bump(t,from:3,out:0.12,size:14)+bump(t,from:3.34,out:0.12,size:14),0),0)}
    guard triple.map(\.way)==[.right],twice.map(\.way)==[.right,.right] else{
        throw LessonError.message("A triple flick must run once, and two double flicks twice, not \(triple.map(\.way.rawValue)) and \(twice.map(\.way.rawValue)).")
    }
    // Two hours of busy pointing: moves to targets, overshoots and corrections, quick wiggles and twists to scroll, with
    // tremor, at 100 Hz. Nothing runs.
    var seed:UInt64=3
    func random(_ low:Double,_ high:Double)->Double{seed=seed&*6364136223846793005&+1442695040888963407;return low+(high-low)*Double(seed>>11)/Double(1<<53)}
    var moves:[(start:Double,over:Double,by:SIMD2<Double>,twist:Double)]=[],clock=0.0
    while clock<7200{
        let kind=random(0,1),angle=random(0,2 * .pi),unit=SIMD2(cos(angle),sin(angle))
        if kind<0.55{
            let over=random(0.12,0.6),size=random(1,25)*0.8
            moves.append((clock,over,unit*size,random(-0.3,0.3)*size));clock+=over
        }else if kind<0.75{
            let over=random(0.1,0.3),size=random(4,15),extra=random(0.15,0.6)
            moves.append((clock,over,unit*size*(1+extra),0));clock+=over+random(0,0.15)
            moves.append((clock,random(0.1,0.3),-unit*size*extra,0));clock+=random(0.1,0.3)
        }else if kind<0.9{
            let over=random(0.08,0.2),size=random(2,10)
            moves.append((clock,over,unit*size,0));clock+=over+random(0,0.2)
            moves.append((clock,random(0.08,0.25),-unit*size*random(0.6,1.2),0));clock+=random(0.08,0.25)
        }else{
            let twist=random(18,35)*(random(0,1)<0.5 ? -1:1),coupled=SIMD2(random(-0.35,0.35),random(-0.35,0.35))*twist,hold=random(0.5,3)
            moves.append((clock,0.3,coupled,twist));clock+=0.3+hold
            moves.append((clock,0.3,-coupled,-twist));clock+=0.3
        }
        clock+=random(0,1)<0.3 ? random(0.05,0.3):random(0.3,1.5)
    }
    var busy=Flick(),reached=SIMD2<Double>(0,0),turned=0.0,active:[(start:Double,over:Double,by:SIMD2<Double>,twist:Double)]=[],next=0,busyRan:[String]=[]
    for step in 0..<720_000{
        let t=Double(step)/100
        while next<moves.count && moves[next].start<=t{active.append(moves[next]);next+=1}
        var aim=reached,twist=turned
        active.removeAll{m in
            let x=(t-m.start)/m.over
            if x>=1{reached+=m.by;turned+=m.twist;aim+=m.by;twist+=m.twist;return true}
            let s=x*x*x*(10-15*x+6*x*x);aim+=m.by*s;twist+=m.twist*s;return false
        }
        let wobble=0.25*sin(2 * .pi*9*t)
        if let way=busy.feed(at:t,twist:twist+wobble,aim:aim+SIMD2(wobble,-0.7*wobble),allowed:true){busyRan.append(String(format:"%.1f s %@",t,way.rawValue))}
        busy.notes=[]
    }
    guard busyRan.isEmpty else{throw LessonError.message("Busy pointing ran flicks: \(busyRan.joined(separator:", ")).")}
    guard busy.remembered<=Int(Flick.memory*100)+2 else{
        throw LessonError.message("After two hours at 100 Hz the flick detector keeps \(busy.remembered) reads, more than \(Flick.memory) s of them.")
    }
    // The space shortcuts as Keyboard Shortcuts stores them: on, changed, off, never set, without a key, or written as
    // strings, which macOS reads too.
    let usual=(CGKeyCode(123),CGEventFlags.maskControl.rawValue)
    let changedTo=FlickShortcut.shortcut(["enabled":true,"value":["parameters":[65535,0,1179648],"type":"standard"]],usual:usual)
    guard FlickShortcut.shortcut(["enabled":true,"value":["parameters":[65535,123,262144],"type":"standard"]],usual:usual).map({$0.0==123 && $0.1==262144})==true,
          changedTo.map({$0.0==0 && $0.1==1179648})==true,FlickShortcut.shortcut(["enabled":false],usual:usual)==nil,
          FlickShortcut.shortcut(nil,usual:usual).map({$0.0==123 && $0.1==262144})==true,
          FlickShortcut.shortcut(["enabled":true,"value":["parameters":[65535,65535,0]]],usual:usual)==nil,
          FlickShortcut.shortcut(["enabled":"0","value":["parameters":["65535","123","262144"]]],usual:usual)==nil,
          FlickShortcut.shortcut(["enabled":"1","value":["parameters":["65535","124","262144"]]],usual:usual).map({$0.0==124 && $0.1==262144})==true,
          FlickShortcut.shortcut(["enabled":true,"value":["parameters":[65535,"abc",262144]]],usual:usual).map({$0.0==123 && $0.1==262144})==true else{
        throw LessonError.message("The Mac's shortcuts to move a space weren't read as Keyboard Shortcuts stores them.")
    }
    // The space keys. replay, the default, sends ⌃→ exactly as the first build did (key 124 with control and an arrow's
    // keypad and fn flags, down and up, which moved the space here), then lets control up. exact puts the WindowServer's
    // value (control and fn for ⌃←) on the key down only. keys presses control around the arrow, as a keyboard does. An
    // arrow's own fn never presses the fn key, and fn goes around a key that doesn't carry it. Every method ends with the
    // shortcut's modifiers up and keeps what the hand holds, the last modifier pressed let go first.
    func method(_ name:String)->FlickShortcut.Method{FlickShortcut.methods.first{$0.name==name}!}
    let replay=FlickShortcut.events(124,flags:.maskControl,method:method("replay")),exact=FlickShortcut.events(123,flags:[.maskControl,.maskSecondaryFn],method:method("exact"))
    let arrow=FlickShortcut.events(124,flags:.maskControl,method:method("keys")),storedWithFn=FlickShortcut.events(123,flags:[.maskControl,.maskSecondaryFn],method:method("keys"))
    let shifted=FlickShortcut.events(124,flags:[.maskControl,.maskAlternate],method:method("replay"),holding:.maskShift)
    let locked=FlickShortcut.events(124,flags:.maskControl,method:method("replay"),holding:.maskAlphaShift)
    let presses:[(CGKeyCode,CGEventFlags)]=[(123,.maskControl),(124,[.maskControl,.maskSecondaryFn]),(49,.maskSecondaryFn),(0,[.maskControl,.maskAlternate,.maskShift,.maskCommand])]
    let endClean=FlickShortcut.methods.allSatisfy{method in presses.allSatisfy{
        FlickShortcut.events($0.0,flags:$0.1,method:method).last?.flags==[] &&
        ($0.1.contains(.maskShift) || FlickShortcut.events($0.0,flags:$0.1,method:method,holding:.maskShift).last?.flags == .maskShift)}}
    guard FlickShortcut.methods[0].name=="replay",
          replay.map(\.key)==[124,124,59],replay.map(\.down)==[true,false,false],replay.map(\.modifier)==[false,false,true],
          replay[0].flags.rawValue==0xA40000,replay[1].flags.rawValue==0xA40000,replay[2].flags==[],
          exact.map(\.key)==[123,123,59],exact[0].flags.rawValue==0x840000,exact[1].flags==[],exact[2].flags==[],
          arrow.map(\.key)==[59,124,124,59],arrow.map(\.down)==[true,true,false,false],arrow.map(\.modifier)==[true,false,false,true],
          arrow[1].flags==[.maskControl,.maskNumericPad,.maskSecondaryFn],arrow[3].flags==[],
          storedWithFn.map(\.key)==[59,123,123,59],storedWithFn[1].flags==[.maskControl,.maskNumericPad,.maskSecondaryFn],
          shifted.map(\.key)==[124,124,58,59],shifted[2].flags==[.maskControl,.maskShift],shifted[3].flags == .maskShift,
          locked.map(\.key)==[124,124,59],locked[0].flags.rawValue==0xA40000,locked[2].flags == .maskAlphaShift,
          FlickShortcut.events(49,flags:.maskSecondaryFn,method:method("replay")).map(\.key)==[63,49,49,63],
          FlickShortcut.events(88,flags:[.maskControl,.maskNumericPad],method:method("replay"))[0].flags==[.maskControl,.maskNumericPad],endClean else{
        throw LessonError.message("A shortcut's keys didn't go out as they should, or a modifier stayed held.")
    }
    // A flick up asks Wispr Flow to start dictating, and the next one, while it runs and within 20 minutes, to stop; only a
    // Wispr Flow that claims wispr-flow:// links gets one.
    let start="wispr-flow://start-hands-free",stop="wispr-flow://stop-hands-free",now=Date()
    guard FlickShortcut.wisprLink(running:true,startedAt:nil,now:now)==start,FlickShortcut.wisprLink(running:true,startedAt:now.addingTimeInterval(-30),now:now)==stop,
          FlickShortcut.wisprLink(running:false,startedAt:now.addingTimeInterval(-30),now:now)==start,
          FlickShortcut.wisprLink(running:true,startedAt:now.addingTimeInterval(-21*60),now:now)==start,
          FlickShortcut.takesWisprLinks(["CFBundleURLTypes":[["CFBundleURLName":"Wispr Flow","CFBundleURLSchemes":["wispr-flow"]]]]),
          !FlickShortcut.takesWisprLinks(["CFBundleURLTypes":[["CFBundleURLSchemes":["other"]]]]),!FlickShortcut.takesWisprLinks(nil) else{
        throw LessonError.message("A flick up wouldn't start and stop Wispr Flow's dictation as it should.")
    }
    var detail="synthetic double flicks four ways at several sizes and speeds, as a wrist makes them, at 50 to 200 Hz in batches, after a wind-up, a quick aim, an aim or a drift the same way, a double flick the other way and a drift toward them, with a short stop inside, through repeated, missing and dropped reads and time going back, and none from one flick, two ways, small, slow, far apart, unequal, diagonal or twisted flicks, sweeps, most swings to and fro from any phase, moving hands, a still case or two hours of busy pointing, each refused for its own reason; the space shortcuts as stored, as numbers or strings, and their keys each way, never leaving a modifier held or dropping Caps Lock; Wispr Flow's links"
    if let fixtures{
        // Recorded flicks and handling, as the session computed the aim (Tests/FlickFixtures.csv beside the tap fixtures):
        // most of the 29 deliberate double flicks run their way, each once, and nothing else runs.
        let recorded=try loadClosedCaseFlickFixtures(fixtures.deletingLastPathComponent().appendingPathComponent("FlickFixtures.csv"))
        let intended:[(way:Flick.Way,at:Double)]=[19.2,20.7,22.2,67.2,70.0,71.7,73.3,81.5,82.7,84.7,85.7,87.2,88.4].map{(Flick.Way.right,$0)} +
            [24.4,25.9,27.4,28.9,30.4,31.9,34.5,75.5,77.2,89.7,91.0,92.1,93.5,94.5,95.8].map{(Flick.Way.left,$0)} + [(Flick.Way.up,65.8)]
        var matched=Set<Int>(),stray:[String]=[]
        for segment in recorded{
            var flick=Flick(),ran:[(t:Double,way:Flick.Way)]=[]
            for row in segment.rows{
                if let way=flick.feed(at:row[0],twist:row[1],aim:SIMD2(row[2],row[3]),allowed:true){ran.append((row[0],way))}
                flick.notes=[]
            }
            for run in ran{
                if segment.name=="flicks",let match=intended.indices.first(where:{!matched.contains($0) && intended[$0].way==run.way && run.t>=intended[$0].at-0.4 && run.t<=intended[$0].at+1.7}){
                    matched.insert(match)
                }
                else{stray.append(String(format:"%@ %@ at %.1f s",segment.name,run.way.rawValue,run.t))}
            }
        }
        let missed=intended.indices.filter{!matched.contains($0)}.map{"\(intended[$0].way.rawValue) at \(intended[$0].at) s"}
        guard recorded.map(\.name).contains("flicks"),stray.isEmpty,matched.count>=24 else{
            throw LessonError.message("Recorded flicks: \(matched.count) of \(intended.count) ran their way, once each (24 did when the detector was tuned), missing \(missed.joined(separator:", ")); \(stray.isEmpty ? "nothing else ran":"these ran too: \(stray.joined(separator:", "))").")
        }
        detail+="; \(matched.count) of \(intended.count) recorded double flicks, once each, and nothing else in \(recorded.count) recorded segments"
        // The tap fixtures' motion through the real orientation code, as in the scroll check: pointing, taps and handling must
        // never flick, with the saved grip and turned four ways by 10° and two by 15°, in batches as the session reads them.
        let segments=try loadClosedCaseTapFixtures(fixtures)
        let context=try makeClosedCaseMotionContext()
        context.evaluateScript("""
        var replayGrip={right:[0.3569,-0.1828,0.0889],up:[0.0134,-0.2423,-0.1655],gravity:[0.7632,-0.4394,0.4738]},replayBias=[0.3,0.7,-0.15];
        function replayTurned(axis,degrees){const a=degrees*Math.PI/360,q=[Math.cos(a),...unit(replayGrip[axis]).map(x=>x*Math.sin(a))];
         return new Grip({right:rotate(q,replayGrip.right),up:rotate(q,replayGrip.up),gravity:replayGrip.gravity});}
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
        var seed:UInt64=1
        let shuffled=(0..<5000).map{_ in seed=seed&*6364136223846793005&+1442695040888963407;return 2+Int(seed>>33)%7}
        let grips=["new Grip(replayGrip)","replayTurned('right',10)","replayTurned('right',-10)","replayTurned('up',10)","replayTurned('up',-10)",
                   "replayTurned('up',15)","replayTurned('up',-15)"]
        var flicked:[String]=[],replays=0
        for segment in segments{
            context.objectForKeyedSubscript("replayFusion")?.call(withArguments:[segment.rows])
            let seconds=((segment.rows.last?[2] ?? 0)-(segment.rows.first?[2] ?? 0))*1e-6
            for grip in grips{
                for sizes in Double(segment.rows.count)/max(seconds,1e-3)>200 ? [[2],[3],[5],[8],shuffled]:[[1],[2],[3]]{
                    guard let batches=context.objectForKeyedSubscript("replayBatches")?.call(withArguments:[context.evaluateScript(grip) as Any,sizes])?.toArray() as? [[Any]],
                          context.exception==nil else{throw LessonError.message("The recorded motion didn't replay: \(context.exception?.toString() ?? "").")}
                    var flick=Flick()
                    for batch in batches{
                        guard batch.count==3,let stamp=batch[1] as? Double,let twist=batch[2] as? [Double],twist.count==5 else{continue}
                        if let way=flick.feed(at:stamp*1e-6,twist:twist[0],aim:SIMD2(twist[1],twist[2]),allowed:true){
                            flicked.append("\(segment.name) (\(grip), \(sizes.count>1 ? "shuffled":"\(sizes[0])-row") batches): \(way.rawValue)")
                        }
                    }
                    replays+=1
                }
            }
        }
        guard flicked.isEmpty else{throw LessonError.message("Recorded pointing, taps or handling flicked: \(flicked.joined(separator:", ")).")}
        detail+="; no flick in \(segments.count) tap fixture segments with the saved grip and turned six ways, in \(replays) batchings"
    }
    print("PASS: closed-case flicks, \(detail)")
}
