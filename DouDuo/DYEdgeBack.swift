import SwiftUI
import UIKit

/// 设置「左滑进博主主页」：在概念 / 简洁等无底条模式下，启用后底部显示极细进度条负责拖动快进，
/// 画面主体任意位置左滑直接进博主主页；关闭则恢复全屏单指横滑快进 + 仅右缘 32pt 左滑进主页。
enum DYSwipeLeftProfile {
    static let key = "douyin_swipe_left_profile_v1"
    static let defaultOn = true
}

/// 左缘右滑返回上一层：通过 UIKit 手势按起手方向仲裁（仅在最左 stripWidth 内且明显向右横滑时才接管），
/// 竖滑与点击 100% 透传，不再用透明 SwiftUI 挡板吃掉左侧首列作品的滚动与点击。
struct DYEdgeBackStrip: ViewModifier {
    var enabled = true
    let action: () -> Void

    /// 感应带宽度：较系统默认略宽（32pt），单手左缘右滑返回与右缘左滑进主页更易触发。
    static let stripWidth: CGFloat = 32
    /// 松手判定：右滑超过 70pt，或预测落点超过 140pt（快速一甩），且横向明显大于纵向。
    static func shouldGoBack(translation: CGSize, predicted: CGSize) -> Bool {
        let horizontal = abs(translation.width) > abs(translation.height) * 1.2
        return horizontal && (translation.width > 70 || predicted.width > 140)
    }

    func body(content: Content) -> some View {
        content.background(
            DYRightSwipeBackInstaller(enabled: enabled, edgeWidth: Self.stripWidth, onBack: action)
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
        )
    }
}

extension EnvironmentValues {
    /// 播放页右缘左滑是否打开作者主页（从作者主页自身点开的作品列表里关闭，避免无效震动）。
    @Entry var dyRightEdgeOpensAuthor = true
}

extension View {
    /// 左缘右滑返回上一层（`enabled = false` 时不挂感应带，不占左缘）。
    func dyEdgeBack(enabled: Bool = true, _ action: @escaping () -> Void) -> some View {
        modifier(DYEdgeBackStrip(enabled: enabled, action: action))
    }

    /// 整页右滑返回（挂在所属 UIViewController.view 上，不挡竖向滚动与点击；适用于纯竖滚的博主主页）。
    func dyRightSwipeBack(enabled: Bool = true, _ action: @escaping () -> Void) -> some View {
        background(DYRightSwipeBackInstaller(enabled: enabled, onBack: action).frame(width: 0, height: 0).allowsHitTesting(false))
    }
}

private struct DYRightSwipeBackInstaller: UIViewRepresentable {
    var enabled: Bool
    var edgeWidth: CGFloat? = nil
    var onBack: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> AnchorView {
        let v = AnchorView()
        v.isUserInteractionEnabled = false
        v.coordinator = context.coordinator
        return v
    }

    func updateUIView(_ view: AnchorView, context: Context) {
        context.coordinator.enabled = enabled
        context.coordinator.edgeWidth = edgeWidth
        context.coordinator.onBack = onBack
        if let host = view.owningViewControllerView { context.coordinator.attach(to: host) }
    }

    static func dismantleUIView(_ view: AnchorView, coordinator: Coordinator) {
        coordinator.detach()
    }

    final class AnchorView: UIView {
        weak var coordinator: Coordinator?

        var owningViewControllerView: UIView? {
            var r: UIResponder? = next
            while let cur = r {
                if let vc = cur as? UIViewController { return vc.view }
                r = cur.next
            }
            return nil
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil, let host = owningViewControllerView {
                coordinator?.attach(to: host)
            } else {
                coordinator?.detach()
            }
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var enabled = true
        var edgeWidth: CGFloat? = nil
        var onBack: () -> Void = {}
        private weak var host: UIView?
        private var pan: UIPanGestureRecognizer?

        func attach(to target: UIView) {
            guard host !== target else { return }
            detach()
            let p = UIPanGestureRecognizer(target: self, action: #selector(handle(_:)))
            p.minimumNumberOfTouches = 1
            p.maximumNumberOfTouches = 1
            p.cancelsTouchesInView = false
            p.delaysTouchesBegan = false
            p.delaysTouchesEnded = false
            p.delegate = self
            p.name = edgeWidth == nil ? "douyin.rightSwipeBack" : "douyin.edgeSwipeBack"
            target.addGestureRecognizer(p)
            host = target
            pan = p
        }

        func detach() {
            if let pan { pan.view?.removeGestureRecognizer(pan) }
            pan = nil
            host = nil
        }

        @objc func handle(_ g: UIPanGestureRecognizer) {
            guard g.state == .ended, enabled, let v = g.view else { return }
            let t = g.translation(in: v)
            let vel = g.velocity(in: v)
            let predicted = CGSize(width: t.x + vel.x * 0.2, height: t.y + vel.y * 0.2)
            if DYEdgeBackStrip.shouldGoBack(translation: CGSize(width: t.x, height: t.y), predicted: predicted) {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onBack()
            }
        }

        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard enabled, let pg = g as? UIPanGestureRecognizer, let v = pg.view else { return false }
            if let edgeWidth {
                let startX = pg.location(in: v).x - pg.translation(in: v).x
                guard startX <= edgeWidth else { return false }
            }
            let vel = pg.velocity(in: v)
            let tr = pg.translation(in: v)
            let dx = abs(vel.x) > 1 ? vel.x : tr.x
            let dy = abs(vel.y) > 1 ? vel.y : tr.y
            return dx > 0 && dx > abs(dy) * 1.35
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }
    }
}
