//
//  AdaEngineMacrosPlugin.swift
//  AdaEngineMacros
//
//  Created by v.prusakov on 2/14/24.
//

import SwiftCompilerPlugin
import SwiftSyntaxMacros

@main
struct AdaEngineMacrosPlugin: CompilerPlugin {
    let providingMacros: [Macro.Type] = [
        ComponentMacro.self,
        AdaScriptInitMacro.self,
        AdaScriptInterfaceMacro.self,
        AdaScriptViewMacro.self,
        EntryMacro.self,
        SystemMacro.self,
        BundleMacro.self,
        PreviewableMacro.self,
        ReplicatedComponentMacro.self,
        NetworkCommandMacro.self,
        NetworkFieldMacro.self,
        LocalOnlyMacro.self,
        StateMacro.self,
    ]
}
