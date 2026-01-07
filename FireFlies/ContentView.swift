//
//  ContentView.swift
//  FireFlies
//
//  Created by Ivan Voznyi on 1/3/26.
//

import SwiftUI

struct ContentView: View {
    
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            
            FireflyView(
                density: 25_000,
                rotationSpeed: 0.5,
                innerRadius: 0.1,
                outterRadius: 1.0
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
        }
    }
}

#Preview {
    ContentView()
}
