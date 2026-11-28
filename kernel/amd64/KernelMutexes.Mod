MODULE KernelMutexes;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Sys := LinuxAMD64Syscalls;

CONST Free = 0; Held = 1; Contended = 2;
	Futex = 202; WaitPrivate = 128; WakePrivate = 129;

(* Zero-initialized, non-recursive, process-local. Do not move or copy a
   mutex in use. Only the owner may unlock it. *)
TYPE Mutex* = RECORD state: SIGNED32 END;

PROCEDURE TryLock*(VAR mutex: Mutex): BOOLEAN;
CODE
	MOV RDX, [RBP + mutex]
	XOR EAX, EAX
	MOV ECX, Held
	LOCK
	CMPXCHG DWORD [RDX], ECX
	SETE AL
END TryLock;

(* XCHG with memory is atomic and supplies acquire and release ordering. *)
PROCEDURE Exchange(VAR word: SIGNED32; value: SIGNED32): SIGNED32;
CODE
	MOV RDX, [RBP + word]
	MOV EAX, [RBP + value]
	XCHG DWORD [RDX], EAX
END Exchange;

PROCEDURE Lock*(VAR mutex: Mutex): SIGNED64;
VAR res: SIGNED64;
BEGIN
	IF TryLock(mutex) THEN RETURN 0 END;
	(* Keep Contended even when acquiring here: an unlock may need to wake
	   another sleeper. WAIT checks the expected value before sleeping. *)
	WHILE Exchange(mutex.state, Contended) # Free DO
		res := Sys.Call6(Futex, ADDRESS OF mutex.state, WaitPrivate, Contended, 0, 0, 0);
		IF (res # 0) & (res # -4) & (res # -11) THEN RETURN res END
	END;
	RETURN 0
END Lock;

PROCEDURE Unlock*(VAR mutex: Mutex): SIGNED64;
VAR res: SIGNED64;
BEGIN
	CASE Exchange(mutex.state, Free) OF
	| Held: RETURN 0
	| Contended:
		res := Sys.Call3(Futex, ADDRESS OF mutex.state, WakePrivate, 1);
		IF res < 0 THEN RETURN res END;
		RETURN 0
	ELSE RETURN -22
	END
END Unlock;

END KernelMutexes.
