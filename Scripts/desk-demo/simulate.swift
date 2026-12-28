// The desk animation's motion: a simulated case on a desk, read by the app's own desk mode.
// It moves an ideal case (slides, lifts and tips), works out what the case's sensors would read, feeds that to
// ClosedCaseDesk, and writes the case's pose and what desk mode made of it for every frame. The tap is only timed here.
// Run it through Scripts/desk-demo/make.sh.
import Foundation

typealias Desk=ClosedCaseDesk
typealias V=SIMD3<Double>

// The world: x to the right, y away from the person, z up, in metres. The case tips about the edge it rests on.
struct Pose{var at=V.zero,axis=V(1,0,0),angle=0.0,lever=V(0,0.025,0.01)}
struct Slide{var from:Double,span:Double,by:SIMD2<Double>}
struct Tip{var from:Double,rise:Double,hold:Double,fall:Double,axis:V,angle:Double,lever:V,name:String}

@main struct Simulate {
    static let rate=200.0,fps=20.0,lead=1.0,length=14.2,tapAt=4.35
    static let halfWidth=0.031,halfHeight=0.0236,sensor=0.01
    static let screen=SIMD2(1512.0,982.0),start=SIMD2(430.0,640.0),button=SIMD2(1168.0,226.0)
    static let tips=[
        Tip(from:5.75,rise:0.32,hold:0.95,fall:0.3,axis:V(1,0,0),angle:-21,lever:V(0,-halfHeight,sensor),name:"back"),
        Tip(from:7.75,rise:0.32,hold:0.95,fall:0.3,axis:V(1,0,0),angle:21,lever:V(0,halfHeight,sensor),name:"front"),
        Tip(from:10.0,rise:0.34,hold:0.42,fall:0.34,axis:V(0,1,0),angle:38,lever:V(-halfWidth,0,sensor),name:"right"),
        Tip(from:11.95,rise:0.34,hold:0.42,fall:0.34,axis:V(0,1,0),angle:-38,lever:V(halfWidth,0,sensor),name:"left")]

    static func ease(_ x:Double)->Double{let s=min(1,max(0,x));return s*s*s*(10-15*s+6*s*s)}
    static func turned(_ v:V,_ k:V,_ degrees:Double)->V{
        let a=degrees * .pi/180;return v*cos(a)+Desk.cross(k,v)*sin(a)+k*Desk.dot(k,v)*(1-cos(a))
    }
    static func pose(_ t:Double,_ slides:[Slide])->Pose{
        var p=Pose()
        for s in slides{let e=ease((t-s.from)/s.span);p.at+=V(s.by.x*e,s.by.y*e,0)}
        for tip in tips where t>tip.from && t<tip.from+tip.rise+tip.hold+tip.fall{
            let after=t-tip.from-tip.rise-tip.hold
            p.axis=tip.axis;p.lever=tip.lever;p.angle=tip.angle*(after>0 ? 1-ease(after/tip.fall):ease((t-tip.from)/tip.rise))
        }
        return p
    }
    struct Result{var cursor:[(t:Double,at:SIMD2<Double>)]=[],scroll:[(t:Double,v:Double)]=[],events:[(t:Double,event:Desk.Event)]=[],notes:[String]=[]}
    static func run(_ slides:[Slide],until end:Double)->Result{
        // The recorded AirPods' frame, lying on a table (see the checks in ClosedCaseDesk.swift).
        let up=Desk.unit(V(-0.767,-0.426,-0.465))!,ahead=Desk.unit(Desk.cross(up,V(0,0,1)))!,right=Desk.cross(ahead,up)
        func body(_ w:V)->V{right*w.x+ahead*w.y+up*w.z}
        var seed:UInt64=11
        func noise(_ size:Double)->V{
            func uniform()->Double{seed=seed&*6364136223846793005&+1442695040888963407;return Double(seed>>11)/Double(1<<53)}
            func one()->Double{(uniform()+uniform()+uniform()+uniform()-2)*size*1.7}
            return V(one(),one(),one())
        }
        func place(_ t:Double)->V{let m=pose(t,slides);return m.at+turned(m.lever,m.axis,m.angle)-m.lever}
        let bias=V(0.5,0.7,-0.2),h=0.002
        var desk=Desk(flat:-up,forward:-ahead),result=Result(),at=start,sum=0.0
        desk.bias=bias
        for i in 0..<Int((end+lead)*rate){
            let t=Double(i)/rate-lead,m=pose(t,slides),a=(place(t+h)-place(t)*2+place(t-h))/(h*h)
            let spin=m.axis*((pose(t+h,slides).angle-pose(t-h,slides).angle)/(2*h))
            let reading=body(turned(V(0,0,-1)-a/Desk.standardGravity,m.axis,-m.angle))+noise(0.0015)
            let gyro=body(turned(spin,m.axis,-m.angle))+bias+noise(0.15),stamp=1e9+(t+lead)*1e6
            let events=desk.feed([[0,12,stamp-1250,0,gyro.x*1e5,gyro.y*1e5,gyro.z*1e5],[0,11,stamp,0,reading.x*1e5,reading.y*1e5,reading.z*1e5]])
            result.events+=events.map{(t,$0)}
            let moved=desk.takeMoved()
            at=SIMD2(min(screen.x-1,max(0,at.x+moved.x)),min(screen.y-1,max(0,at.y+moved.y)))
            sum+=desk.scrollVelocity/rate
            result.cursor.append((t,at));result.scroll.append((t,sum))
        }
        result.notes=desk.notes
        return result
    }
    static func main() throws {
        // Two slides to look around, then one that brings the pointer onto the button, found by trying.
        var slides=[Slide(from:0.55,span:0.46,by:SIMD2(0.046,-0.012)),Slide(from:1.45,span:0.46,by:SIMD2(-0.030,0.030)),
                    Slide(from:2.45,span:0.5,by:SIMD2(0.03,0.01))]
        for _ in 0..<40{
            let end=run(slides,until:3.6).cursor.last!.at,miss=button-end
            if abs(miss.x)<2,abs(miss.y)<2{break}
            slides[2].by+=SIMD2(miss.x,-miss.y)*0.00005
        }
        let result=run(slides,until:length)
        var frames:[[String:Any]]=[]
        for f in 0..<Int(length*fps){
            let t=Double(f)/fps,i=Int((t+lead)*rate),p=pose(t,slides)
            let tip=tips.first{t>$0.from && t<$0.from+$0.rise+$0.hold+$0.fall}
            frames.append(["t":t,"x":p.at.x,"y":p.at.y,"axis":tip==nil ? "none":(tip!.axis.x==1 ? "x":"y"),"angle":p.angle,"tip":tip?.name ?? "none",
                           "cursor":[result.cursor[i].at.x,result.cursor[i].at.y],"scroll":result.scroll[i].v])
        }
        let spaces=result.events.compactMap{e->[String:Any]? in if case .space(let way)=e.event{return ["t":e.t,"way":way]};return nil}
        let out:[String:Any]=["fps":fps,"length":length,"tap":tapAt,"screen":[screen.x,screen.y],"button":[button.x,button.y],"frames":frames,"spaces":spaces]
        try JSONSerialization.data(withJSONObject:out,options:[.sortedKeys]).write(to:URL(fileURLWithPath:CommandLine.arguments[1]))
        for e in result.events{print(String(format:"%6.2f s",e.t),e.event)}
        for s in slides{print(String(format:"slide at %.2f s: %.1f cm right, %.1f cm away",s.from,s.by.x*100,s.by.y*100))}
        print("pointer after the slides:",result.cursor[Int((3.6+lead)*rate)].at,"scrolled to",(result.scroll.map(\.v).min()!,result.scroll.map(\.v).max()!),"ends at",result.scroll.last!.v)
    }
}
