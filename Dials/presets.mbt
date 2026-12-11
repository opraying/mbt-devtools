///|
/// Portable 3D raymarch presets for `shape3d` / `shape3dType` dials.

///|
#derive(Eq, Debug)
pub(all) struct Shape3dPreset {
  label : String
  shape_type : String
  json : String
}

///|
pub fn shape3d_presets() -> Array[Shape3dPreset] {
  [
    {
      label: "Ribbon",
      shape_type: "ribbon",
      json: "{\"type\":\"ribbon\",\"angle\":0,\"twist\":50,\"width\":40,\"thickness\":20,\"seed\":0}",
    },
    {
      label: "Sphere",
      shape_type: "sphere",
      json: "{\"type\":\"sphere\",\"rotX\":0,\"rotY\":0,\"rotZ\":0,\"spinX\":0,\"spinY\":0.1,\"spinZ\":0,\"radius\":60}",
    },
    {
      label: "Torus",
      shape_type: "torus",
      json: "{\"type\":\"torus\",\"rotX\":-90,\"rotY\":0,\"rotZ\":0,\"spinX\":0,\"spinY\":0.05,\"spinZ\":0,\"outerRadius\":60,\"tubeRadius\":25}",
    },
    {
      label: "Box",
      shape_type: "box",
      json: "{\"type\":\"box\",\"rotX\":15,\"rotY\":0,\"rotZ\":0,\"spinX\":0,\"spinY\":0.1,\"spinZ\":0,\"sizeX\":50,\"sizeY\":50,\"sizeZ\":50,\"rounding\":20}",
    },
    {
      label: "Capsule",
      shape_type: "capsule",
      json: "{\"type\":\"capsule\",\"rotX\":0,\"rotY\":0,\"rotZ\":0,\"spinX\":0,\"spinY\":0.1,\"spinZ\":0,\"radius\":25,\"height\":80}",
    },
    {
      label: "Möbius",
      shape_type: "mobius",
      json: "{\"type\":\"mobius\",\"rotX\":-30,\"rotY\":0,\"rotZ\":0,\"spinX\":0,\"spinY\":0.05,\"spinZ\":0,\"ringRadius\":60,\"halfWidth\":30,\"thickness\":8}",
    },
  ]
}

///|
pub fn extract_shape3d_type(raw : String) -> String? {
  let parsed : Result[Json, @json.ParseError] = Ok(@json.parse(raw)) catch {
    err => Err(err)
  }
  match parsed {
    Ok(Object(map)) =>
      match map.get("type") {
        Some(String(t)) => Some(t)
        _ => None
      }
    _ => None
  }
}

///|
pub fn shape3d_preset_options(
  overrides~ : Array[(String, String)] = [],
) -> Array[(String, String)] {
  if overrides.length() > 0 {
    return overrides
  }
  shape3d_presets().map(fn(p) { (p.label, p.json) })
}

///|
pub fn shape3d_default_json(seeded : String?, meta_default : String?) -> String {
  let presets = shape3d_presets()
  for candidate in [seeded, meta_default] {
    match candidate {
      Some(raw) if raw.length() > 0 => {
        for preset in presets {
          if preset.json == raw {
            return raw
          }
        }
        match extract_shape3d_type(raw) {
          Some(shape_type) =>
            for preset in presets {
              if preset.shape_type == shape_type {
                return preset.json
              }
            }
          None => ()
        }
      }
      _ => ()
    }
  }
  presets[0].json
}
