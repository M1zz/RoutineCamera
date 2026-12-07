//
//  SekkiWidgetBundle.swift
//  SekkiWidget (위젯 익스텐션 타깃)
//

import WidgetKit
import SwiftUI

@main
struct SekkiWidgetBundle: WidgetBundle {
    var body: some Widget {
        SekkiWidget()
        SekkiAteAllControl()
    }
}
