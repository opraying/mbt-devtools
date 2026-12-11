///|
/// Per-frame expansion / encode (`expandFrames` / `tapeFromFrames`).

///|
pub(all) struct TapeFrameInput {
  catch_up : Int32
  net : String?
  io : String?
}

///|
pub(all) struct FrameInput {
  touches : Array[Double]?
  touch_surfaces : Array[Int32]?
  widgets : Array[RingWidget]?
  catch_up : Int32
  net : String?
  io : String?
  host : Array[Json]?
}

///|
/// Expand catchUp / net / io sparse tracks (throws via Err on malformation).
pub fn expand_tape_frame_inputs(
  tape : Tape,
) -> Result[Array[TapeFrameInput], String] {
  let total = tape.frames
  let catch_up : Array[Int32] = Array::make(total, 1)
  let seen : Array[Bool] = Array::make(total, false)
  let net : Array[String?] = Array::make(total, None)
  let io : Array[String?] = Array::make(total, None)
  match tape.catch_up {
    None => ()
    Some(rows) =>
      for row in rows {
        let (frame, steps) = row
        if frame < 0 || frame >= total {
          return Err("tape catchUp frame \{frame} is outside 0..\{total - 1}")
        }
        if seen[frame] {
          return Err("tape catchUp frame \{frame} is duplicated")
        }
        seen[frame] = true
        if steps < 1 || steps > MAX_CATCH_UP {
          return Err(
            "tape catchUp frame \{frame} steps must be an integer 1..\{MAX_CATCH_UP}",
          )
        }
        catch_up[frame] = steps
      }
  }
  match tape.net {
    None => ()
    Some(rows) =>
      for row in rows {
        let (frame, batch) = row
        if frame < 0 || frame >= total {
          return Err("tape net frame \{frame} is outside 0..\{total - 1}")
        }
        if net[frame] is Some(_) {
          return Err("tape net frame \{frame} is duplicated")
        }
        net[frame] = Some(batch)
      }
  }
  match tape.io {
    None => ()
    Some(rows) =>
      for row in rows {
        let (frame, events) = row
        if frame < 0 || frame >= total {
          return Err("tape io frame \{frame} is outside 0..\{total - 1}")
        }
        if io[frame] is Some(_) {
          return Err("tape io frame \{frame} is duplicated")
        }
        io[frame] = Some(events.stringify())
      }
  }
  let out : Array[TapeFrameInput] = []
  for i in 0..<total {
    out.push({ catch_up: catch_up[i], net: net[i], io: io[i], })
  }
  Ok(out)
}

///|
pub fn expand_tape_widgets(tape : Tape) -> Array[Array[RingWidget]?] {
  let total = tape.frames
  let out : Array[Array[RingWidget]?] = Array::make(total, None)
  match tape.widgets {
    None => ()
    Some(rows) =>
      for row in rows {
        let (frame, events) = row
        if frame >= 0 && frame < total && events.length() > 0 {
          let decoded : Array[RingWidget] = []
          for e in events {
            decoded.push(widget_row_to_ring(e))
          }
          out[frame] = Some(decoded)
        }
      }
  }
  out
}

///|
fn widget_row_to_ring(e : WidgetRow) -> RingWidget {
  match e.value {
    Text(s) => { id: e.id, k: e.kind, v: None, t: Some(s), }
    Num(n) => { id: e.id, k: e.kind, v: Some(n), t: None, }
  }
}

///|
pub fn expand_tape_host(tape : Tape) -> Array[Array[Json]?] {
  let total = tape.frames
  let out : Array[Array[Json]?] = Array::make(total, None)
  match tape.host {
    None => ()
    Some(rows) =>
      for row in rows {
        let (frame, facts) = row
        if frame >= 0 && frame < total && facts.length() > 0 {
          out[frame] = Some(facts)
        }
      }
  }
  out
}

///|
pub fn expand_frames(tape : Tape) -> Result[Array[FrameInput], String] {
  let tracks = tape.tracks()
  let touches = expand_tape_touch(tracks)
  let surfaces = expand_tape_touch_surfaces(tracks)
  let widgets = expand_tape_widgets(tape)
  let frame_inputs = match expand_tape_frame_inputs(tape) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let host = if tape.host is Some(_) {
    Some(expand_tape_host(tape))
  } else {
    None
  }
  let out : Array[FrameInput] = []
  for f in 0..<tape.frames {
    let h = match host {
      Some(arr) => arr[f]
      None => None
    }
    let fi = frame_inputs[f]
    out.push({
      touches: touches[f],
      touch_surfaces: surfaces[f],
      widgets: widgets[f],
      catch_up: fi.catch_up,
      net: fi.net,
      io: fi.io,
      host: h,
    })
  }
  Ok(out)
}

///|
/// Inverse of `expand_frames`.
pub fn tape_from_frames(
  frames : Array[FrameInput],
  app : String?,
  env : Json?,
) -> Tape {
  let touch : Array[(Int32, Array[Array[Double]])] = []
  let touch_surfaces : Array[(Int32, Array[Int32])] = []
  let widgets : Array[(Int32, Array[WidgetRow])] = []
  let catch_up : Array[(Int32, Int32)] = []
  let net : Array[(Int32, String)] = []
  let io : Array[(Int32, Json)] = []
  let host : Array[(Int32, Array[Json])] = []
  for i in 0..<frames.length() {
    let f = frames[i]
    match f.host {
      Some(facts) => if facts.length() > 0 { host.push((i, facts)) }
      None => ()
    }
    match f.touches {
      Some(words) =>
        if words.length() > 0 {
          let tuples : Array[Array[Double]] = []
          for w in words {
            tuples.push(tape_contact(w))
          }
          touch.push((i, tuples))
          match f.touch_surfaces {
            Some(s) => {
              let mut any = false
              for v in s {
                if v == 1 {
                  any = true
                }
              }
              if any {
                let n = if s.length() < words.length() {
                  s.length()
                } else {
                  words.length()
                }
                let slice : Array[Int32] = []
                for j in 0..<n {
                  slice.push(if s[j] == 1 { 1 } else { 0 })
                }
                touch_surfaces.push((i, slice))
              }
            }
            None => ()
          }
        }
      None => ()
    }
    match f.widgets {
      Some(events) =>
        if events.length() > 0 {
          let rows : Array[WidgetRow] = []
          for e in events {
            rows.push(encode_ring_widget(e))
          }
          widgets.push((i, rows))
        }
      None => ()
    }
    if f.catch_up > 1 {
      catch_up.push((i, f.catch_up))
    }
    match f.net {
      Some(batch) => net.push((i, batch))
      None => ()
    }
    match f.io {
      Some(batch) => {
        let parsed = @json.parse(batch) catch { _ => Json::null() }
        match parsed {
          Array(_) as j => io.push((i, j))
          _ => ()
        }
      }
      None => ()
    }
  }
  {
    app,
    frames: frames.length(),
    touch: if touch.length() > 0 {
      Some(touch)
    } else {
      None
    },
    touch_surfaces: if touch_surfaces.length() > 0 {
      Some(touch_surfaces)
    } else {
      None
    },
    widgets: if widgets.length() > 0 {
      Some(widgets)
    } else {
      None
    },
    catch_up: if catch_up.length() > 0 {
      Some(catch_up)
    } else {
      None
    },
    net: if net.length() > 0 {
      Some(net)
    } else {
      None
    },
    io: if io.length() > 0 {
      Some(io)
    } else {
      None
    },
    host: if host.length() > 0 {
      Some(host)
    } else {
      None
    },
    env,
    start_frame: Some(0),
    origin: None,
    bodies: None,
    io_bytes: None,
  }
}
