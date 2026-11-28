MODULE KernelMutexes;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT F := KernelFutexes;

CONST Free = 0; Held = 1; Contended = 2;

(* Zero-initialized, non-recursive, process-local. Do not move or copy a
   mutex in use. Only the owner may unlock it. *)
TYPE Mutex* = RECORD state: SIGNED32 END;

PROCEDURE TryLock*(VAR mutex: Mutex): BOOLEAN;
BEGIN RETURN F.CompareExchange(mutex.state, Free, Held) = Free
END TryLock;

PROCEDURE Lock*(VAR mutex: Mutex): SIGNED64;
VAR res: SIGNED64;
BEGIN
	IF TryLock(mutex) THEN RETURN 0 END;
	(* Keep Contended even when acquiring here: an unlock may need to wake
	   another sleeper. WAIT checks the expected value before sleeping. *)
	WHILE F.Exchange(mutex.state, Contended) # Free DO
		res := F.Wait(mutex.state, Contended);
		IF res # 0 THEN RETURN res END
	END;
	RETURN 0
END Lock;

PROCEDURE Unlock*(VAR mutex: Mutex): SIGNED64;
BEGIN
	CASE F.Exchange(mutex.state, Free) OF
	| Held: RETURN 0
	| Contended: RETURN F.WakeOne(mutex.state)
	ELSE RETURN -22
	END
END Unlock;

END KernelMutexes.
