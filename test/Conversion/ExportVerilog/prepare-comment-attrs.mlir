// RUN: circt-opt %s --pass-pipeline='builtin.module(any(prepare-for-emission))' | FileCheck %s

hw.module @CommentAttrs(in %a : i1, out out : i1) {
  // CHECK: %module_wire = sv.wire {comment = "module wire"} : !sv.net<i1>
  %module_wire = hw.wire %a {comment = "module wire"} : i1

  sv.always {
    // CHECK: %procedural_wire = sv.var {comment = "procedural wire"} : !sv.var<i1>
    %procedural_wire = hw.wire %a {comment = "procedural wire"} : i1
    sv.assert %procedural_wire, immediate
  }

  hw.output %module_wire : i1
}
