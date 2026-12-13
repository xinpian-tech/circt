//===-- LTLPasses.td - LTL pass definition file ------------*- tablegen -*-===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//
//
// This file defines the passes that work on the LTL dialect.
//
//===----------------------------------------------------------------------===//

#ifndef CIRCT_DIALECT_LTL_LTLPASSES_TD
#define CIRCT_DIALECT_LTL_LTLPASSES_TD

include "mlir/Pass/PassBase.td"

def CanonicalizeLTLClocksPass : Pass<"ltl-canonicalize-clocks"> {
  let summary = "Canonicalize equivalent LTL clocks and hoist common clocks";
  let description = [{
    Normalizes equivalent clock SSA values used by explicit-clock LTL
    operations (peeling transparent `seq.from_clock`, `seq.to_clock`,
    `hw.wire`, and single-driver `sv.wire`/`sv.read_inout` aliases) and hoists
    shared clocks on `ltl.concat` sequences into `ltl.clocked_concat`.

    Hoisting single-clock concatenations into `ltl.clocked_concat` makes
    single-clock SVA concatenation semantics explicit in the IR so that
    downstream passes and `ExportVerilog` preserve nullable left-hand sequence
    operands (such as `a[*0:1] ##1 b`) without ad-hoc clock inference.
  }];
  let dependentDialects = ["circt::ltl::LTLDialect"];
}

#endif // CIRCT_DIALECT_LTL_LTLPASSES_TD
