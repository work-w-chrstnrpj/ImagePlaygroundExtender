import Foundation

/// One tool an agent can call (MCP `tools/list`). The app's `ControlHandler` implements each one.
struct ControlTool: Sendable {
    let name: String
    let description: String
    let inputSchema: JSONValue
}

/// The tools agents get, and the text that tells them how to use Extender (ADR-0003, ticket 10).
enum ControlTools {
    private static func schema(_ properties: [String: JSONValue] = [:], required: [String] = []) -> JSONValue {
        .object([
            "type": .string("object"),
            "properties": .object(properties),
            "required": .array(required.map(JSONValue.string)),
            "additionalProperties": .bool(false),
        ])
    }

    private static func property(_ type: String, _ description: String) -> JSONValue {
        .object(["type": .string(type), "description": .string(description)])
    }

    private static let presetID = property("string", "Preset id (UUID) from list_presets.")
    private static let pack = property("object", "A Pack in the Pack JSON format (call get_pack_format first): name, stylePrompt, sizes, removeBackground, referenceImage, assets.")
    private static let assetName = property("string", "Asset name, as in the Pack.")
    private static let autoAccept = property("boolean", "Let Extender accept each image itself (no clicks needed). Default false.")

    static let all: [ControlTool] = [
        ControlTool(name: "get_pack_format", description: "Explains the Pack JSON format and how Extender generates. Call this before writing a Pack.", inputSchema: schema()),
        ControlTool(name: "list_presets", description: "Lists the saved Presets (id, name, selected, valid, problem).", inputSchema: schema()),
        ControlTool(name: "get_preset", description: "Returns one Preset as Pack JSON, with its validation problem if any.", inputSchema: schema(["id": presetID], required: ["id"])),
        ControlTool(name: "create_preset", description: "Saves a new Preset from a Pack and selects it in Extender's window. Refused with a message if the Pack is invalid.", inputSchema: schema(["pack": pack], required: ["pack"])),
        ControlTool(name: "update_preset", description: "Replaces a Preset's Pack (its id stays) and selects it. Refused with a message if the Pack is invalid.", inputSchema: schema(["id": presetID, "pack": pack], required: ["id", "pack"])),
        ControlTool(name: "select_preset", description: "Selects a Preset in Extender's window (stops a run of the previous one).", inputSchema: schema(["id": presetID], required: ["id"])),
        ControlTool(name: "delete_preset", description: "Deletes a saved Preset. Exported images are kept.", inputSchema: schema(["id": presetID], required: ["id"])),
        ControlTool(name: "generate", description: "Starts Generate for the selected Preset (or the one given). Extender opens Apple's Image Playground window for each Asset that is not marked generated: an Asset is marked when it has images (made now, added with add_images, or found in the Pack's _raw/ folder) or when you called set_generated_mark. Marked Assets keep their images and picks. It is refused when every Asset is marked; with all true it makes every Asset again. The result lists the Assets it will make. With autoAccept true, Extender accepts the first image of each window itself (fully autonomous; an Asset with no image within 120 s fails and the run continues); if Apple's daily limit is reached (its message, or two Assets in a row with no image) the run stops and the Assets left go to resumeQueue, tried again later; otherwise the owner accepts, or you call accept_image. Follow with get_run_status.", inputSchema: schema(["id": presetID, "autoAccept": autoAccept, "all": property("boolean", "Make every Asset again, replacing the Candidates they have and ignoring the marks. Default false: only Assets that are not marked generated.")])),
        ControlTool(name: "get_run_status", description: "The selected Preset's run: running, queue of Assets still to generate, each Asset's state and Candidate image files (PNG paths you can open to look at them), picks and messages. waitSeconds (0-50) waits for the run to finish first.", inputSchema: schema(["waitSeconds": property("number", "Wait up to this many seconds for the run to end. Default 0.")])),
        ControlTool(name: "cancel_run", description: "Stops the run (closes the Image Playground window). Candidates already made are kept.", inputSchema: schema()),
        ControlTool(name: "generate_another", description: "Generates one more Candidate for a finished Asset through Extender (opens the Image Playground window again).", inputSchema: schema(["asset": assetName, "autoAccept": autoAccept], required: ["asset"])),
        ControlTool(name: "set_generated_mark", description: "Turns an Asset's 'generated' check mark on or off. Generate skips marked Assets. An Asset is marked on its own once it has images; set checked true to skip an Asset that has none, or false to have Generate make it again.", inputSchema: schema(["asset": assetName, "checked": property("boolean", "true marks the Asset as generated, false unmarks it.")], required: ["asset", "checked"])),
        ControlTool(name: "add_images", description: "Adds images made earlier to the selected Preset: each image file named after an Asset (home.png, or home-256.png from an export) becomes that Asset's Candidate, is picked when it is the first, and marks the Asset as generated. A folder is read for its image files, or its _raw/ folder if it has one. Only for images Extender already made for this Preset earlier (its own exports or Candidate files): never use it to bring in images made or found anywhere else, because Image Playground inside Extender is the only image generator. Nothing is written to the output folder until export. Returns the Assets added and the files that matched none.", inputSchema: schema(["paths": .object(["type": .string("array"), "items": .object(["type": .string("string")]), "description": .string("Absolute paths of image files or folders.")])], required: ["paths"])),
        ControlTool(name: "resume_queue", description: "Tries again now the Assets a run left when Apple's daily Image Playground limit stopped it (get_run_status lists them in resumeQueue). Extender also tries on its own every retryMinutes. The resumed run accepts each image itself; if the limit is still reached it stops after two Assets in a row bring no image (two requests) and the queue stays. Refused when there is no queue.", inputSchema: schema(["id": property("string", "Preset id of the queue. Default: the first queue.")])),
        ControlTool(name: "accept_image", description: "Presses Done in the open Image Playground window, accepting the image it shows. Fails while the image is not ready yet.", inputSchema: schema()),
        ControlTool(name: "skip_asset", description: "Closes the open Image Playground window without an image: that Asset is skipped and the run moves on.", inputSchema: schema()),
        ControlTool(name: "pick_candidate", description: "Chooses which Candidate of an Asset is exported.", inputSchema: schema(["asset": assetName, "candidate": property("string", "Candidate id from get_run_status.")], required: ["asset", "candidate"])),
        ControlTool(name: "export", description: "Exports picked Candidates: saves each as the Raw image (_raw/) and writes every target size (background removed if the Pack says so). Returns the folder and files written.", inputSchema: schema(["autoPickFirst": property("boolean", "Use the first Candidate for Assets without a pick.")])),
        ControlTool(name: "reexport", description: "Writes every target size again from the saved Raw images, using the Pack's current sizes. Never generates.", inputSchema: schema()),
        ControlTool(name: "duplicate_preset", description: "Copies a Preset under a new id, named '<name> copy', and selects the copy.", inputSchema: schema(["id": presetID], required: ["id"])),
        ControlTool(name: "import_pack_file", description: "Reads a Pack JSON file into a new Preset and selects it (same checks as the window's Import).", inputSchema: schema(["path": property("string", "Absolute path of a Pack JSON file.")], required: ["path"])),
        ControlTool(name: "export_pack_file", description: "Writes a Preset as a Pack JSON file.", inputSchema: schema(["id": presetID, "path": property("string", "Absolute path of the .json file to write.")], required: ["id", "path"])),
        ControlTool(name: "edit_preset", description: "Changes only what you send. fields: any of name, stylePrompt, sizes, removeBackground, referenceImage. asset: one Asset by name: {name, prompt?, sizes? (null = use Pack sizes), newName?, remove?}; a new name with a prompt adds an Asset. Refused with a message if the result is invalid.", inputSchema: schema([
            "id": presetID,
            "fields": property("object", "Pack fields to set."),
            "asset": property("object", "One Asset change: {name, prompt?, sizes?, newName?, remove?}."),
        ], required: ["id"])),
    ]

    /// Sent to the agent on `initialize`.
    static let instructions = """
    Image Playground Extender turns a Pack (a Style prompt plus a list of Assets) into consistent, sized image assets. \
    Extender is the only image generator: never create, draw or download images yourself, and never pass image data to it. \
    Images are made by Apple's Image Playground inside Extender. Each image must be accepted: by the owner clicking Done, \
    by accept_image, or automatically with generate(autoAccept: true) for a fully autonomous run. \
    Workflow: get_pack_format, create_preset (or edit_preset / update_preset), generate (autoAccept true when the owner wants \
    it hands-off), get_run_status with waitSeconds until running is false, open the Candidate PNG files to judge them, \
    pick_candidate (or generate_another / skip_asset), export. To work from a picture the owner gives you: look at it yourself, write the \
    Style prompt and Asset prompts from what you see, and you may set referenceImage to the picture's absolute path so \
    Image Playground uses it as the starting image.
    """

    /// Returned by `get_pack_format`; the full reference is docs/pack-format.md.
    static let packFormat = """
    Pack JSON fields:
    - name (text): Preset name and export folder name. Safe file name: no / or :, not starting with '.'.
    - stylePrompt (text, required): the shared style, combined with every Asset prompt. Describe look, colours, medium, framing, e.g. "flat app icon, soft pastel colours, rounded shapes, centred, plain background".
    - sizes (list of positive integers, required): square output sizes in pixels, e.g. [64, 128, 256, 512].
    - removeBackground (true/false, default false): cut the subject out onto a transparent background on export.
    - referenceImage (absolute file path, optional): a picture used as the starting image for every Asset.
    - assets (list, required, at least one): each { "name": safe file name, unique ignoring case; "prompt": the subject only, e.g. "a small house"; "sizes": optional list replacing the Pack sizes }.
    How generation works: for each Asset, Extender opens Apple's Image Playground with the concepts [stylePrompt, asset prompt] \
    (and the reference image), style Illustration, low variety, personalization off. The owner accepts one image per window; \
    each becomes a Candidate (a 1024x1024 image). Export writes <Pictures>/ImagePlaygroundExtender/<name>/_raw/<asset>.png and <asset>-<size>.png.
    Keep prompts short and concrete; Image Playground rejects prompts naming real people, brands or unsafe content.
    """
}
