// Moving an event from one host to another: what's decided, and what a host does about it. models/moving.qnt is the same,
// and says why. Nothing here waits, or knows of files or addresses: server/decide.mbt and server/moves.mbt have those.
//
// A copy goes by its name in the cloud. A turn goes by its number and its host, as its folder does: 57-iad.

///|
/// What the admin's machine has decided about an event, and says when it's asked.
#derive(Eq, ToJson, FromJson)
pub(all) struct Said {
  name : String
  /// Goes up with every decision about any event, so that an old answer can be told from a new one.
  version : Int32
  /// The host that has the event, or "": then it's showcase's.
  owner : String
  turn : Int32
  /// The copy that this turn started from.
  from : String
  /// The host that it's being moved to, or "", and the number of that turn.
  to : String
  next : Int32
  /// Without waiting for the owner.
  forced : Bool
  /// The owner's last copy, once it has closed the event and said so. Until then, "".
  last : String
}

///|
/// What a host has of an event on its disk: whose turn's it is, the copy that it began from, and if there's anything in it that isn't in the cloud.
#derive(Eq)
pub(all) struct Disk {
  turn : String
  from : String
  unsent : Bool
}

///|
/// What a host tells the admin's machine: that it has closed the event, and which copy is its last, or that it has loaded a copy for its turn.
#derive(Eq, ToJson, FromJson)
pub(all) struct Report {
  host : String
  name : String
  version : Int32
  turn : String
  copy : String
  ready : Bool
}

///|
/// What a host is to do about an event.
#derive(Eq)
pub(all) enum Act {
  /// It's here, and may be changed.
  Open
  /// It's here, and may be looked at. Send what isn't sent yet, and say which copy is the last.
  Close
  /// It's here, and may be looked at. There's nothing more to do.
  Wait
  /// It's this host's, but what's on its disk isn't: load the last copy of its own turn.
  Again
  /// It's coming here. The owner hasn't said yet which copy to load.
  Coming
  /// It's coming here: load this copy.
  Load(String)
  /// It's coming here, whatever the owner says: load the last copy that there is of the owner's turn.
  Newest
  /// It's coming here, and it's loaded: say so.
  Ready
  /// Another host has it.
  Away(String)
  /// It's showcase's.
  Elsewhere
}

///|
pub(all) suberror Refused {
  Refused(String)
}

///|
pub fn Said::folder(self : Said) -> String {
  "\{self.turn}-\{self.owner}"
}

///|
pub fn Said::next_folder(self : Said) -> String {
  "\{self.next}-\{self.to}"
}

///|
/// An event that was never moved.
pub fn start(name : String, owner : String, from : String) -> Said {
  {
    name,
    version: 1,
    owner,
    turn: 1,
    from,
    to: "",
    next: 0,
    forced: false,
    last: "",
  }
}

///|
/// What `host` is to do, with this on its disk.
pub fn Said::act(self : Said, host : String, disk : Disk?) -> Act {
  if self.owner == host {
    // It may have said that it was ready, lost its disk, and loaded an older copy: so it's not only the turn that has to be the same.
    if !(disk is Some(disk) &&
      disk.turn == self.folder() &&
      disk.from == self.from) {
      Again
    } else if self.to == "" {
      Open
    } else if self.forced || self.last != "" {
      Wait
    } else {
      Close
    }
  } else if self.to == host {
    if disk is Some(disk) && disk.turn == self.next_folder() {
      Ready
    } else if self.forced {
      Newest
    } else if self.last != "" {
      Load(self.last)
    } else {
      Coming
    }
  } else if self.owner == "" {
    Elsewhere
  } else {
    Away(self.owner)
  }
}

// ---- The admin's machine. `version` is the next one, and higher than any before it.

///|
pub fn Said::move_to(
  self : Said,
  host : String,
  version : Int32,
  forced~ : Bool,
) -> Said raise Refused {
  if self.owner == "" {
    raise Refused("it's showcase's, which can't hand it over yet")
  }
  if self.to != "" {
    raise Refused("it's being moved to \{self.to} already")
  }
  if self.owner == host {
    raise Refused("it's there already")
  }
  { ..self, version, to: host, next: version, forced, last: "", }
}

///|
/// Goes on without waiting for the owner.
pub fn Said::force(self : Said, version : Int32) -> Said raise Refused {
  if self.to == "" {
    raise Refused("it isn't being moved")
  }
  if self.forced {
    raise Refused("that's been said already")
  }
  { ..self, version, forced: true, }
}

///|
pub fn Said::cancel(self : Said, version : Int32) -> Said raise Refused {
  if self.to == "" {
    raise Refused("it isn't being moved")
  }
  { ..self, version, to: "", next: 0, forced: false, last: "", }
}

///|
/// What a report changes, if it does. What's reported of a move that was cancelled, or of another, doesn't.
pub fn Said::take(self : Said, report : Report, version : Int32) -> Said? {
  if self.to == "" || report.name != self.name || report.copy == "" {
    None
  } else if report.ready {
    if report.host == self.to && report.turn == self.next_folder() {
      Some({
        ..self,
        version,
        owner: self.to,
        turn: self.next,
        from: report.copy,
        to: "",
        next: 0,
        forced: false,
        last: "",
      })
    } else {
      None
    }
  } else if report.host == self.owner &&
    report.version == self.version &&
    report.turn == self.folder() {
    Some({ ..self, version, last: report.copy, })
  } else {
    None
  }
}
