MODULE KernelFutexes;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Sys := LinuxAMD64Syscalls;

(* Private futex words are naturally aligned and have a stable address.
   Both atomic operations return the previous value and order memory accesses. *)
PROCEDURE CompareExchange*(VAR word: SIGNED32; expected, value: SIGNED32): SIGNED32;
CODE
	MOV RDX, [RBP + word]
	MOV EAX, [RBP + expected]
	MOV ECX, [RBP + value]
	LOCK
	CMPXCHG DWORD [RDX], ECX
END CompareExchange;

PROCEDURE Exchange*(VAR word: SIGNED32; value: SIGNED32): SIGNED32;
CODE
	MOV RDX, [RBP + word]
	MOV EAX, [RBP + value]
	XCHG DWORD [RDX], EAX
END Exchange;

(* Zero means recheck the predicate, including on EINTR or EAGAIN. *)
PROCEDURE Wait*(VAR word: SIGNED32; expected: SIGNED32): SIGNED64;
VAR res: SIGNED64;
BEGIN
	res := Sys.Call6(202, ADDRESS OF word, 128, expected, 0, 0, 0);
	IF (res = -4) OR (res = -11) THEN RETURN 0 END;
	RETURN res
END Wait;

PROCEDURE WakeOne*(VAR word: SIGNED32): SIGNED64;
VAR res: SIGNED64;
BEGIN
	res := Sys.Call3(202, ADDRESS OF word, 129, 1);
	IF res < 0 THEN RETURN res END;
	RETURN 0
END WakeOne;

END KernelFutexes.
