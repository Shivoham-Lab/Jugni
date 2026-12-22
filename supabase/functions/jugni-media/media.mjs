const limit = 8 * 1024 * 1024 + 128;
const empty = status => new Response(null, {status});

export async function media(req, sdk, env, send = fetch) {
  const url = new URL(req.url);
  const op = url.searchParams.get("op");
  const key = url.searchParams.get("key") ?? "";
  if (req.method !== "POST" || !["GET","HEAD","PUT","DELETE"].includes(op) ||
      !/^(?:[a-f0-9]{64}(?:\.part\d{1,5})?|probe-\d{1,20})$/.test(key)) return empty(400);
  const authorization = req.headers.get("authorization");
  if (!authorization?.startsWith("Bearer ")) return empty(401);
  const {project, key: apikey, ...options} = env;
  if (!project || !apikey || !options.cloud_name || !options.api_key || !options.api_secret) return empty(503);
  try {
    const auth = await send(project + "/auth/v1/user", {headers:{authorization,apikey}});
    if (!auth.ok) return empty(auth.status >= 500 ? 503 : 401);
    const user = await auth.json();
    if (!user.email_confirmed_at || !/^[a-f0-9-]{36}$/.test(user.id)) return empty(403);
    const public_id = "jugni/" + user.id + "/" + key;
    const now = Math.floor(Date.now()/1000);
    const config = {...options, resource_type:"raw", type:"authenticated", secure:true, signature_algorithm:"sha256"};
    if (op === "GET" || op === "HEAD") {
      const link = sdk.private_download_url(public_id, undefined, {...config, expires_at: now+120});
      const response = await send(link);
      if (!response.ok) return empty(response.status === 404 ? 404 : 502);
      if (op === "HEAD") {
        await response.body?.cancel();
        return empty(200);
      }
      return new Response(response.body, {headers:{"Content-Type":"application/octet-stream","Cache-Control":"private, no-store"}});
    }
    const params = {public_id, timestamp:now, type:"authenticated"};
    const data = new FormData();
    if (op === "PUT") {
      const size = Number(req.headers.get("content-length"));
      if (size > limit || !req.body) return empty(413);
      const chunks = [];
      let total = 0;
      for await (const chunk of req.body) {
        total += chunk.byteLength;
        if (total > limit) return empty(413);
        chunks.push(chunk);
      }
      if (!total || (size && total !== size)) return empty(400);
      data.set("file", new Blob(chunks), "track.bin");
    }
    const signed = sdk.sign_request(params, config);
    for (const [name,value] of Object.entries(signed)) data.set(name,String(value));
    const action = op === "PUT" ? "upload" : "destroy";
    const result = await send("https://api.cloudinary.com/v1_1/"+options.cloud_name+"/raw/"+action,
      {method:"POST",body:data});
    if (!result.ok) return empty(result.status === 429 ? 429 : 502);
    const saved = await result.json();
    if (op === "PUT" ? saved.public_id !== public_id : !["ok","not found"].includes(saved.result)) return empty(502);
    return empty(200);
  } catch {
    return empty(502);
  }
}
