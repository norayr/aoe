MODULE KernelLoadedWorkers;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Instances := KernelInstances, T := KernelThreads,
	M := KernelMutexes, IO := KernelIO, Sys := LinuxAMD64Syscalls;

TYPE Worker = POINTER TO RECORD
	self: ADDRESS; next: Worker
END;

VAR mutex: M.Mutex; first,last: Worker; low,high: ADDRESS;

(* Cannot safely unwind or unmap an image after losing track of a worker.
   Fail the whole process, not just the calling thread. *)
PROCEDURE Abort(CONST message: ARRAY OF CHAR);
VAR ignored: SIGNED64;
BEGIN IO.ErrorLine(message); ignored := Sys.Call3(231,1,0,0); HALT(106) END Abort;

PROCEDURE Lock;
BEGIN IF M.Lock(mutex) # 0 THEN Abort('loaded workers: cannot acquire lock') END END Lock;

PROCEDURE Unlock;
BEGIN IF M.Unlock(mutex) # 0 THEN Abort('loaded workers: cannot release lock') END END Unlock;

(* The shell invokes one image at a time in this process. A forked shell
   stage has its own scope; there is no asynchronous unload. *)
PROCEDURE Open*(codeStart,codeLimit: ADDRESS);
BEGIN
	Lock;
	IF (low # 0) OR (first # NIL) OR (last # NIL) OR (codeStart <= 0) OR (codeLimit <= codeStart) THEN
		Abort('loaded workers: invalid image scope')
	END;
	low := codeStart; high := codeLimit;
	Unlock
END Open;

(* Only the dynamic resolver binds KernelInstances.Activate to this wrapper.
   Keep both the object and the descriptor reachable until Linux reaps the
   worker. Publish under the lock after Start, so a join cannot race startup. *)
PROCEDURE Activate*(body: T.Body; self: ADDRESS);
VAR w: Worker; pc: ADDRESS;
BEGIN
	NEW(w);
	IF w = NIL THEN Abort('loaded workers: cannot track worker') END;
	w.self := self; pc := SYSTEM.VAL(ADDRESS,body);
	Lock;
	IF (low = 0) OR (pc < low) OR (pc >= high) OR (self = 0) THEN Abort('loaded workers: invalid worker body') END;
	IF Instances.Start(body,self) # 0 THEN Abort('loaded workers: cannot start worker') END;
	IF last = NIL THEN first := w ELSE last.next := w END;
	last := w;
	Unlock
END Activate;

(* Only the invoking thread joins. Release the lock while waiting: a worker
   can start another worker right up to its return. After the last join the
   list can no longer grow, so it is safe to close the image scope. *)
PROCEDURE Drain*;
VAR w: Worker;
BEGIN
	Lock;
	WHILE first # NIL DO
		w := first; Unlock;
		IF Instances.JoinAddress(w.self) # 0 THEN Abort('loaded workers: cannot join worker') END;
		Lock; first := w.next
	END;
	last := NIL; low := 0; high := 0;
	Unlock
END Drain;

END KernelLoadedWorkers.
