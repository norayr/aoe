MODULE KernelMonitors;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, M := KernelMutexes, N := KernelNotifications;

TYPE Predicate* = PROCEDURE(context: ADDRESS): BOOLEAN;
	Link = POINTER {UNSAFE, UNTRACED} TO Waiter;
	Waiter = RECORD next: Link; predicate: Predicate; context: ADDRESS; notice: N.Notification END;
	Queue = RECORD head, tail: Link END;
	Monitor* = RECORD {FINAL} lock: M.Mutex; reserved: BOOLEAN; conditions, entrants: Queue END;

VAR empty: N.Notification;

(* After publishing a stack frame to the queue it is unsafe to unwind on a
   synchronization error. Valid, aligned private futexes retry EINTR/EAGAIN
   in KernelFutexes; other failures here indicate a broken runtime invariant. *)
PROCEDURE Check(result: SIGNED64);
BEGIN IF result # 0 THEN HALT(101) END END Check;

PROCEDURE Append(VAR q: Queue; w: Link);
BEGIN
	w.next := NIL; w.notice := empty;
	IF q.tail = NIL THEN q.head := w ELSE q.tail.next := w END;
	q.tail := w
END Append;

(* All links, predicates and the reservation are accessed under m.lock. *)
PROCEDURE TakeReady(VAR q: Queue): Link;
VAR w, prev: Link;
BEGIN
	w := q.head; prev := NIL;
	WHILE w # NIL DO
		IF (w.predicate = NIL) OR w.predicate(w.context) THEN
			IF prev = NIL THEN q.head := w.next ELSE prev.next := w.next END;
			IF q.tail = w THEN q.tail := prev END;
			RETURN w
		END;
		prev := w; w := w.next
	END;
	RETURN NIL
END TakeReady;

PROCEDURE Leave*(VAR m: Monitor);
VAR next: Link;
BEGIN
	next := TakeReady(m.conditions);
	IF next = NIL THEN next := TakeReady(m.entrants) END;
	m.reserved := next # NIL;
	IF next # NIL THEN Check(N.Signal(next.notice)) END;
	Check(M.Unlock(m.lock))
END Leave;

PROCEDURE Resume(VAR m: Monitor; VAR w: Waiter);
BEGIN
	Check(N.Wait(w.notice)); Check(M.Lock(m.lock));
	(* The sender has finished using w. Only the selected waiter gets here. *)
	m.reserved := FALSE
END Resume;

PROCEDURE Enter*(VAR m: Monitor);
VAR w: Waiter;
BEGIN
	Check(M.Lock(m.lock));
	IF m.reserved THEN
		w.predicate := NIL; w.context := 0; Append(m.entrants, SYSTEM.VAL(Link, ADDRESS OF w));
		Check(M.Unlock(m.lock)); Resume(m, w)
	END
END Enter;

(* Called by the owner with a nonblocking predicate of monitor-protected data.
   The callback may execute on another thread; context stays live until return. *)
PROCEDURE WaitUntil*(VAR m: Monitor; predicate: Predicate; context: ADDRESS);
VAR w: Waiter;
BEGIN
	IF predicate(context) THEN RETURN END;
	w.predicate := predicate; w.context := context;
	Append(m.conditions, SYSTEM.VAL(Link, ADDRESS OF w));
	Leave(m); Resume(m, w)
END WaitUntil;

END KernelMonitors.
