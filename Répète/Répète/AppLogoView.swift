import SwiftUI

struct AppLogoView: View {
    var size: CGFloat = 80
    
    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            
            // 1. Draw Left and Right Loops
            drawHalfLoop(isLeft: true, context: &context, width: w, height: h)
            drawHalfLoop(isLeft: false, context: &context, width: w, height: h)
            
            // 2. Draw Center Signal Waves
            drawSignalWaves(context: &context, width: w, height: h)
        }
        .frame(width: size, height: size)
        .padding(8)
    }
    
    // MARK: - Drawing Helpers
    
    private func drawHalfLoop(isLeft: Bool, context: inout GraphicsContext, width: CGFloat, height: CGFloat) {
        let strokeColor = Color(red: 0.28, green: 0.35, blue: 0.43) // Slate gray from Main Icon
        let directionMultiplier: CGFloat = isLeft ? -1 : 1
        let centerX = width / 2 + (20 * directionMultiplier)
        let centerY = height / 2
        
        let loopRadius: CGFloat = width * 0.16
        let stemLength: CGFloat = width * 0.12
        
        // Top loop center
        let topLoopCenter = CGPoint(x: centerX + (loopRadius * directionMultiplier), y: centerY - loopRadius)
        // Bottom loop center
        let bottomLoopCenter = CGPoint(x: centerX + (loopRadius * directionMultiplier), y: centerY + loopRadius)
        
        var path = Path()
        
        // Start at the middle stem point
        path.move(to: CGPoint(x: centerX, y: centerY))
        
        // Draw horizontal connector to vertical line
        path.addLine(to: CGPoint(x: centerX + (stemLength * directionMultiplier), y: centerY))
        
        // Draw up to top loop start
        path.addLine(to: CGPoint(x: centerX + (stemLength * directionMultiplier), y: centerY - loopRadius))
        
        // Draw top loop circle
        path.addArc(
            center: topLoopCenter,
            radius: loopRadius,
            startAngle: .degrees(isLeft ? 0 : 180),
            endAngle: .degrees(isLeft ? -360 : 540),
            clockwise: isLeft
        )
        
        // Draw vertical line down connecting loops
        path.addLine(to: CGPoint(x: centerX + (stemLength * directionMultiplier), y: centerY + loopRadius))
        
        // Draw bottom loop circle
        path.addArc(
            center: bottomLoopCenter,
            radius: loopRadius,
            startAngle: .degrees(isLeft ? 0 : 180),
            endAngle: .degrees(isLeft ? 360 : -180),
            clockwise: !isLeft
        )
        
        // Connect back to the vertical stem line
        path.addLine(to: CGPoint(x: centerX + (stemLength * directionMultiplier), y: centerY))
        
        // Stroke the loop outline
        context.stroke(
            path,
            with: .color(strokeColor),
            style: StrokeStyle(lineWidth: width * 0.08, lineCap: .round, lineJoin: .round)
        )
    }
    
    private func drawSignalWaves(context: inout GraphicsContext, width: CGFloat, height: CGFloat) {
        let signalColor = Color(red: 0.58, green: 0.63, blue: 0.68) // Soft gray waves
        let center = CGPoint(x: width / 2, y: height / 2)
        
        let waveRadii: [CGFloat] = [width * 0.12, width * 0.22]
        
        for radius in waveRadii {
            // Draw top wave arc
            var topPath = Path()
            topPath.addArc(
                center: center,
                radius: radius,
                startAngle: .degrees(-140),
                endAngle: .degrees(-40),
                clockwise: false
            )
            context.stroke(
                topPath,
                with: .color(signalColor),
                style: StrokeStyle(lineWidth: width * 0.04, lineCap: .round)
            )
            
            // Draw bottom wave arc
            var bottomPath = Path()
            bottomPath.addArc(
                center: center,
                radius: radius,
                startAngle: .degrees(40),
                endAngle: .degrees(140),
                clockwise: false
            )
            context.stroke(
                bottomPath,
                with: .color(signalColor),
                style: StrokeStyle(lineWidth: width * 0.04, lineCap: .round)
            )
        }
    }
}

struct AppLogoView_Previews: PreviewProvider {
    static var previews: some View {
        ZStack {
            Color(red: 0.94, green: 0.94, blue: 0.94) // Match original background
                .edgesIgnoringSafeArea(.all)
            AppLogoView(size: 150)
        }
    }
}
