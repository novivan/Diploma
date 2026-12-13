import AppKit
import AVFoundation

let width = 540
let height = 960
let frameRate: Int32 = 4
let duration = 60
let palette = (background: NSColor(srgbRed: 0.06, green: 0.09, blue: 0.15, alpha: 1),
               accent: NSColor(srgbRed: 0.39, green: 0.90, blue: 0.75, alpha: 1))
let nodes = [CGPoint(x: 125, y: 545), CGPoint(x: 410, y: 605), CGPoint(x: 300, y: 385)]
let edges = [(0, 1), (0, 2), (2, 1)]

struct Slide {
    let title: String
    let body: String
    let highlights: [Int]
}

let lessons: [(String, [Slide])] = [
    ("101", [
        Slide(title: "Что такое граф?", body: "Граф описывает объекты и связи между ними.", highlights: []),
        Slide(title: "Вершины", body: "Каждая точка на рисунке — вершина. Здесь их три: A, B и C.", highlights: []),
        Slide(title: "Рёбра", body: "Линия между A и B — ребро. Оно показывает связь двух вершин.", highlights: [0]),
        Slide(title: "Где встречаются графы?", body: "В карте города вершины — перекрёстки, а рёбра — дороги между ними.", highlights: [0, 1, 2]),
        Slide(title: "Проверь себя", body: "Сколько рёбер выходит из A? Два: одно к B, одно к C.", highlights: [0, 1])
    ]),
    ("102", [
        Slide(title: "Как пройти по графу?", body: "Путь — это последовательность вершин, между которыми есть рёбра.", highlights: []),
        Slide(title: "Прямой путь", body: "Из A в B можно попасть за один шаг по ребру A–B.", highlights: [0]),
        Slide(title: "Путь через C", body: "Из A идём в C, затем из C в B. Это путь из двух рёбер.", highlights: [1, 2]),
        Slide(title: "Длина пути", body: "В графе без весов длина пути равна числу рёбер. У наших путей длины 1 и 2.", highlights: [1, 2]),
        Slide(title: "Проверь себя", body: "Если убрать ребро A–B, сможем дойти до B? Да, через C.", highlights: [1, 2])
    ])
]

func drawText(_ text: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, rect: CGRect) {
    (text as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading],
                           attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight),
                                        .foregroundColor: color])
}

func draw(_ slide: Slide, in context: CGContext, lesson: Int, frame: Int) {
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    defer { NSGraphicsContext.restoreGraphicsState() }

    context.setFillColor(palette.background.cgColor)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    drawText("ГРАФЫ  /  УРОК 0\(lesson)", size: 23, weight: .semibold, color: palette.accent,
             rect: CGRect(x: 42, y: 845, width: 456, height: 45))
    drawText(slide.title, size: 46, weight: .bold, color: .white,
             rect: CGRect(x: 42, y: 700, width: 456, height: 140))
    for (index, edge) in edges.enumerated() {
        let highlighted = slide.highlights.contains(index)
        context.setStrokeColor(highlighted ? palette.accent.cgColor : NSColor.darkGray.cgColor)
        context.setLineWidth(highlighted ? 9 : 5)
        context.move(to: nodes[edge.0])
        context.addLine(to: nodes[edge.1])
        context.strokePath()
    }
    for (name, node) in zip(["A", "B", "C"], nodes) {
        context.setFillColor(palette.accent.cgColor)
        context.fillEllipse(in: CGRect(x: node.x - 26, y: node.y - 26, width: 52, height: 52))
        drawText(name, size: 27, weight: .bold, color: palette.background,
                 rect: CGRect(x: node.x - 10, y: node.y - 16, width: 35, height: 36))
    }
    drawText(slide.body, size: 32, weight: .medium, color: .white,
             rect: CGRect(x: 42, y: 112, width: 456, height: 195))
    context.setFillColor(NSColor.darkGray.cgColor)
    context.fill(CGRect(x: 42, y: 65, width: 456, height: 6))
    context.setFillColor(palette.accent.cgColor)
    context.fill(CGRect(x: 42, y: 65, width: 456 * CGFloat(frame + 1) / CGFloat(duration * Int(frameRate)), height: 6))
}

func render(id: String, slides: [Slide], lesson: Int, output: URL) async throws {
    let writer = try AVAssetWriter(url: output.appendingPathComponent("\(id).mp4"), fileType: .mp4)
    writer.shouldOptimizeForNetworkUse = true
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: width,
        AVVideoHeightKey: height,
        AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 300_000]
    ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
        kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height,
        kCVPixelBufferCGImageCompatibilityKey as String: true,
        kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
    ])
    writer.add(input)
    guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
    writer.startSession(atSourceTime: .zero)
    let frames = duration * Int(frameRate)
    guard let pool = adaptor.pixelBufferPool else { throw CocoaError(.fileWriteUnknown) }

    for frame in 0..<frames {
        while !input.isReadyForMoreMediaData {
            guard writer.status == .writing else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
            try await Task.sleep(for: .milliseconds(5))
        }
        try autoreleasepool {
            var buffer: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer) == kCVReturnSuccess,
                  let buffer else { throw CocoaError(.fileWriteUnknown) }
            CVPixelBufferLockBaseAddress(buffer, [])
            defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
            guard let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)
            else { throw CocoaError(.fileWriteUnknown) }
            draw(slides[frame * slides.count / frames], in: context, lesson: lesson, frame: frame)
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(frame), timescale: frameRate))
            else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        }
    }

    writer.endSession(atSourceTime: CMTime(seconds: Double(duration), preferredTimescale: frameRate))
    input.markAsFinished()
    await writer.finishWriting()
    guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
}

guard CommandLine.arguments.count == 2 else {
    fatalError("Usage: swift generate-demo-media.swift <empty output directory>")
}
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
for (index, lesson) in lessons.enumerated() {
    try await render(id: lesson.0, slides: lesson.1, lesson: index + 1, output: output)
}
