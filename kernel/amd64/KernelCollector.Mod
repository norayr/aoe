MODULE KernelCollector;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Heaps, Args := KernelArguments, Images := KernelImageRoots,
	Elf := KernelStaticRoots, S := KernelSignals, T := KernelThreads;

TYPE Scan = RECORD sp,top,first,limit: ADDRESS; reclaimed: SIGNED64 END;
	ScanPtr = POINTER {UNSAFE, UNTRACED} TO Scan;

PROCEDURE Enable*(): SIGNED64;
BEGIN RETURN T.EnablePause() END Enable;

PROCEDURE ThreadRoot(arg,descriptor,workerArg: ADDRESS);
BEGIN Heaps.MarkCandidate(descriptor); Heaps.MarkCandidate(workerArg) END ThreadRoot;

PROCEDURE WorkerStack(arg,bottom,top: ADDRESS; CONST regs: S.Registers);
CONST RedZone = 128;
VAR first: ADDRESS;
BEGIN
	first := ADDRESS OF regs; Heaps.MarkRange(first,first+SIZEOF(S.Registers));
	first := bottom;
	IF regs.sp-bottom > RedZone THEN first := regs.sp-RedZone END;
	Heaps.MarkRange(first,top)
END WorkerStack;

PROCEDURE Image(arg,first,limit: ADDRESS);
BEGIN Heaps.MarkRange(first,limit) END Image;

PROCEDURE Sweep(arg: ADDRESS);
VAR s: ScanPtr;
BEGIN
	s := SYSTEM.VAL(ScanPtr,arg);
	Heaps.MarkRange(s.sp,s.top); Heaps.MarkRange(s.first,s.limit);
	Images.VisitPinned(Image,0);
	s.reclaimed := Heaps.Finish(TRUE)
END Sweep;

(* Entry thread only. At a normal Fox procedure call the caller saves
   live registers on the stack (FoxIntermediateBackend.SaveRegisters).
   Do not call from hand-written code with hidden live heap pointers. *)
PROCEDURE Collect*(): SIGNED64;
VAR s: Scan; bottom,top: ADDRESS; result: SIGNED64;
BEGIN
	IF T.CurrentStack(bottom,top) THEN RETURN -35 END;
	s.sp := SYSTEM.GetStackPointer(); s.top := Args.EntryStackTop();
	IF (s.sp > s.top) OR ~Elf.Writable(s.first,s.limit) THEN RETURN -22 END;
	Images.Pin; Heaps.BeginCollection;
	result := T.PauseAndRun(ThreadRoot,WorkerStack,Sweep,ADDRESS OF s);
	Heaps.EndCollection; Images.Unpin;
	IF result # 0 THEN RETURN result END;
	RETURN s.reclaimed
END Collect;

END KernelCollector.
