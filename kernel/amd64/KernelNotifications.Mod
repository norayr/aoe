MODULE KernelNotifications;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT F := KernelFutexes;

CONST Empty = 0; Pending = 1; Waiting = 2;

(* One receiver, any number of senders. A zeroed notification is empty.
   Signals coalesce until consumed. Keep its address stable until all callers
   have returned, including a sender completing its wake syscall. *)
TYPE Notification* = RECORD state: SIGNED32 END;

PROCEDURE Signal*(VAR n: Notification): SIGNED64;
BEGIN
	IF F.Exchange(n.state, Pending) = Waiting THEN RETURN F.WakeOne(n.state) END;
	RETURN 0
END Signal;

PROCEDURE TryTake*(VAR n: Notification): BOOLEAN;
BEGIN RETURN F.CompareExchange(n.state, Pending, Empty) = Pending
END TryTake;

PROCEDURE Wait*(VAR n: Notification): SIGNED64;
VAR res: SIGNED64; previous: SIGNED32;
BEGIN
	LOOP
		IF TryTake(n) THEN RETURN 0 END;
		previous := F.CompareExchange(n.state, Empty, Waiting);
		IF previous # Pending THEN
			(* If Signal wins here, the kernel observes Pending and won't sleep. *)
			res := F.Wait(n.state, Waiting);
			IF res # 0 THEN
				previous := F.CompareExchange(n.state, Waiting, Empty);
				RETURN res
			END
		END
	END
END Wait;

END KernelNotifications.
