//===- CanonicalizeLTLClocks.cpp - Canonicalize LTL clock values ----------===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//
//
// Canonicalizes equivalent clock SSA values on explicit-clock LTL operations
// and hoists shared clocks on `ltl.concat` into `ltl.clocked_concat`.
//
//===----------------------------------------------------------------------===//

#include "circt/Dialect/HW/HWOps.h"
#include "circt/Dialect/LTL/LTLOps.h"
#include "circt/Dialect/LTL/LTLPasses.h"
#include "circt/Dialect/SV/SVOps.h"
#include "circt/Dialect/Seq/SeqOps.h"
#include "mlir/IR/Builders.h"
#include "mlir/IR/Dominance.h"
#include "mlir/Pass/Pass.h"
#include "llvm/ADT/DenseMap.h"
#include "llvm/ADT/SmallPtrSet.h"
#include "llvm/ADT/SmallVector.h"

namespace circt {
namespace ltl {
#define GEN_PASS_DEF_CANONICALIZELTLCLOCKSPASS
#include "circt/Dialect/LTL/LTLPasses.h.inc"
} // namespace ltl
} // namespace circt

using namespace mlir;
using namespace circt;
using namespace ltl;

namespace {

struct ClockKey {
  ltl::ClockEdge edge;
  Value clock;

  bool operator==(const ClockKey &other) const {
    return edge == other.edge && clock == other.clock;
  }
  bool operator!=(const ClockKey &other) const { return !(*this == other); }
};

/// Peel transparent clock alias operations (`hw.wire`, `seq.from_clock`,
/// `seq.to_clock`, and single-driver `sv.read_inout` of an `sv.wire`) to find
/// the underlying canonical clock root value.
static Value getCanonicalClockRoot(Value v) {
  SmallPtrSet<Value, 8> visited;
  while (v && visited.insert(v).second) {
    if (auto wire = v.getDefiningOp<hw::WireOp>()) {
      v = wire.getInput();
      continue;
    }
    if (auto fromClk = v.getDefiningOp<seq::FromClockOp>()) {
      v = fromClk.getInput();
      continue;
    }
    if (auto toClk = v.getDefiningOp<seq::ToClockOp>()) {
      v = toClk.getInput();
      continue;
    }
    if (auto read = v.getDefiningOp<sv::ReadInOutOp>()) {
      if (auto svWire = read.getInput().getDefiningOp<sv::WireOp>()) {
        Value driver;
        bool singleDriver = true;
        for (Operation *user : svWire->getUsers()) {
          if (isa<sv::ReadInOutOp>(user))
            continue;
          if (auto assign = dyn_cast<sv::AssignOp>(user);
              assign && assign.getDest() == svWire.getResult() &&
              assign->getBlock() == svWire->getBlock()) {
            if (driver) {
              singleDriver = false;
              break;
            }
            driver = assign.getSrc();
            continue;
          }
          singleDriver = false;
          break;
        }
        if (singleDriver && driver) {
          v = driver;
          continue;
        }
      }
    }
    break;
  }
  return v;
}

/// Return the mutable clock operand of an explicit-clock LTL operation, or
/// nullptr if `op` does not carry an explicit clock operand.
static OpOperand *getExplicitClockOperand(Operation *op) {
  if (auto atom = dyn_cast<ClockedAtomOp>(op))
    return &atom.getClockMutable();
  if (auto delay = dyn_cast<ClockedDelayOp>(op))
    return &delay.getClockMutable();
  if (auto concat = dyn_cast<ClockedConcatOp>(op))
    return &concat.getClockMutable();
  if (auto repeat = dyn_cast<ClockedRepeatOp>(op))
    return &repeat.getClockMutable();
  if (auto goTo = dyn_cast<ClockedGoToRepeatOp>(op))
    return &goTo.getClockMutable();
  if (auto nonConsec = dyn_cast<ClockedNonConsecutiveRepeatOp>(op))
    return &nonConsec.getClockMutable();
  if (auto until = dyn_cast<ClockedUntilOp>(op))
    return &until.getClockMutable();
  if (auto eventually = dyn_cast<ClockedEventuallyOp>(op))
    return &eventually.getClockMutable();
  if (auto past = dyn_cast<ClockedPastOp>(op))
    return &past.getClkMutable();
  return nullptr;
}

/// Return the explicit `(edge, clock)` pair for clocked LTL sequence/property
/// ops (excluding `ClockedPastOp`, which produces an integer value).
static std::optional<ClockKey> getDirectClockKey(Operation *op) {
  if (auto atom = dyn_cast<ClockedAtomOp>(op))
    return ClockKey{atom.getEdge(), atom.getClock()};
  if (auto delay = dyn_cast<ClockedDelayOp>(op))
    return ClockKey{delay.getEdge(), delay.getClock()};
  if (auto concat = dyn_cast<ClockedConcatOp>(op))
    return ClockKey{concat.getEdge(), concat.getClock()};
  if (auto repeat = dyn_cast<ClockedRepeatOp>(op))
    return ClockKey{repeat.getEdge(), repeat.getClock()};
  if (auto goTo = dyn_cast<ClockedGoToRepeatOp>(op))
    return ClockKey{goTo.getEdge(), goTo.getClock()};
  if (auto nonConsec = dyn_cast<ClockedNonConsecutiveRepeatOp>(op))
    return ClockKey{nonConsec.getEdge(), nonConsec.getClock()};
  if (auto until = dyn_cast<ClockedUntilOp>(op))
    return ClockKey{until.getEdge(), until.getClock()};
  if (auto eventually = dyn_cast<ClockedEventuallyOp>(op))
    return ClockKey{eventually.getEdge(), eventually.getClock()};
  return std::nullopt;
}

static bool dominatesAll(Value candidate, ArrayRef<OpOperand *> uses,
                         DominanceInfo &domInfo) {
  for (OpOperand *use : uses) {
    if (!domInfo.dominates(candidate, use->getOwner()))
      return false;
  }
  return true;
}

static void canonicalizeClocksInBlock(Block &block, DominanceInfo &domInfo) {
  // Phase 1: Collect equivalent clock SSA values used by explicit-clock LTL
  // operations and unify aliases that resolve to the same canonical clock root.
  DenseMap<Value, Value> firstFromClock;
  DenseMap<Value, SmallVector<OpOperand *>> rootToUses;
  DenseMap<Value, SmallVector<Value>> rootToDistinctClocks;

  for (Operation &op : block) {
    if (auto fromClk = dyn_cast<seq::FromClockOp>(&op)) {
      Value root = getCanonicalClockRoot(fromClk.getInput());
      firstFromClock.try_emplace(root, fromClk.getResult());
      continue;
    }
    if (OpOperand *clkOperand = getExplicitClockOperand(&op)) {
      Value clk = clkOperand->get();
      Value root = getCanonicalClockRoot(clk);
      rootToUses[root].push_back(clkOperand);
      auto &distinct = rootToDistinctClocks[root];
      if (!llvm::is_contained(distinct, clk))
        distinct.push_back(clk);
    }
  }

  for (auto &[root, uses] : rootToUses) {
    auto &distinct = rootToDistinctClocks[root];
    if (distinct.size() <= 1)
      continue;

    // Pick a single dominating `i1` clock SSA value for all uses sharing this
    // canonical clock root. Prefer the underlying `i1` root itself, then the
    // first `seq.from_clock` on that root, then the first dominating value.
    Value canonicalClk;
    if (root.getType().isInteger(1) && dominatesAll(root, uses, domInfo)) {
      canonicalClk = root;
    } else if (auto it = firstFromClock.find(root);
               it != firstFromClock.end() &&
               dominatesAll(it->second, uses, domInfo)) {
      canonicalClk = it->second;
    } else {
      for (Value candidate : distinct) {
        if (dominatesAll(candidate, uses, domInfo)) {
          canonicalClk = candidate;
          break;
        }
      }
    }
    if (!canonicalClk)
      continue;
    for (OpOperand *use : uses) {
      if (use->get() != canonicalClk)
        use->set(canonicalClk);
    }
  }

  // Phase 2: Bottom-up O(N) memoized common-clock analysis over sequence ops
  // in SSA order. Hoist uniform-clock `ltl.concat` ops to `ltl.clocked_concat`.
  DenseMap<Value, ClockKey> commonClock;
  SmallVector<Operation *> toErase;

  for (Operation &op : llvm::make_early_inc_range(block)) {
    if (auto direct = getDirectClockKey(&op)) {
      commonClock[op.getResult(0)] = *direct;
      continue;
    }

    if (auto concat = dyn_cast<ConcatOp>(&op)) {
      if (concat.getInputs().empty())
        continue;
      std::optional<ClockKey> shared;
      bool uniform = true;
      for (Value input : concat.getInputs()) {
        auto it = commonClock.find(input);
        if (it == commonClock.end()) {
          uniform = false;
          break;
        }
        if (!shared) {
          shared = it->second;
        } else if (*shared != it->second) {
          uniform = false;
          break;
        }
      }
      if (!uniform || !shared)
        continue;

      OpBuilder builder(concat);
      auto clocked =
          ClockedConcatOp::create(builder, concat.getLoc(), shared->edge,
                                  shared->clock, concat.getInputs());
      concat.replaceAllUsesWith(clocked.getResult());
      commonClock[clocked.getResult()] = *shared;
      toErase.push_back(concat);
      continue;
    }

    if (isa<AndOp, OrOp, IntersectOp>(&op) &&
        isa<SequenceType>(op.getResult(0).getType())) {
      if (op.getNumOperands() == 0)
        continue;
      std::optional<ClockKey> shared;
      bool uniform = true;
      for (Value input : op.getOperands()) {
        auto it = commonClock.find(input);
        if (it == commonClock.end()) {
          uniform = false;
          break;
        }
        if (!shared) {
          shared = it->second;
        } else if (*shared != it->second) {
          uniform = false;
          break;
        }
      }
      if (uniform && shared)
        commonClock[op.getResult(0)] = *shared;
    }
  }

  for (Operation *op : toErase)
    op->erase();
}

struct CanonicalizeLTLClocksPass
    : public ltl::impl::CanonicalizeLTLClocksPassBase<
          CanonicalizeLTLClocksPass> {
  void runOnOperation() override {
    Operation *rootOp = getOperation();
    DominanceInfo domInfo(rootOp);
    rootOp->walk(
        [&](Block *block) { canonicalizeClocksInBlock(*block, domInfo); });
  }
};

} // namespace
