import assert from "node:assert/strict";
import {createRequire} from "node:module";
import {media} from "../supabase/functions/jugni-media/media.mjs";
const cloudinary = globalThis.Deno
  ? (await import("npm:cloudinary@2.8.0")).default
  : createRequire(import.meta.url)("cloudinary");
const sdk=cloudinary.v2.utils;
const env={project:"https://example.supabase.co",key:"anon",cloud_name:"example",api_key:"test",api_secret:"fake"};
const id="a".repeat(64);
const objects=new Map();
async function send(url,opts){
 if(url.startsWith(env.project)) {
   const user=opts.headers.authorization.split(" ")[1];
   return user==="bad"?new Response(null,{status:401}):Response.json({id:user.repeat(36),email_confirmed_at:"confirmed"});
 }
 const endpoint=new URL(url);
 assert.equal(endpoint.hostname,"api.cloudinary.com");
 if(endpoint.pathname.endsWith("download")){
   const key=endpoint.searchParams.get("public_id");
   assert.equal(endpoint.searchParams.get("type"),"authenticated");
   assert(endpoint.searchParams.has("signature"));
   return objects.has(key)?new Response(objects.get(key)):new Response(null,{status:404});
 }
 const body=opts.body;
 assert.equal(body.get("type"),"authenticated");
 assert(body.get("signature"));
 const public_id=body.get("public_id");
 if(endpoint.pathname.endsWith("destroy")){
   objects.delete(public_id);
   return Response.json({result:"ok"});
 }
 objects.set(public_id,await body.get("file").arrayBuffer());
 return Response.json({public_id});
}
function call(op,user="a",key=id){
 return media(new Request("https://example.org/?op="+op+"&key="+key,{method:"POST",headers:{authorization:"Bearer "+user,"content-length":"3"},body:"abc"}),sdk,env,send);
}
assert.equal((await call("PUT","bad")).status,401);
assert.equal((await call("PUT","a","../other")).status,400);
assert.equal((await call("PUT","a",id+".part1")).status,200);
assert.equal(await (await call("GET","a",id+".part1")).text(),"abc");
assert.equal((await call("DELETE","a",id+".part1")).status,200);
assert.equal((await media(new Request("https://example.org/?op=PUT&key="+id,{
  method:"POST",headers:{authorization:"Bearer a"},body:new Uint8Array(8*1024*1024+129)
}),sdk,env,send)).status,413);
assert.equal((await call("PUT")).status,200);
assert.equal((await call("GET","b")).status,404);
assert.equal((await call("HEAD")).status,200);
assert.equal(await (await call("GET")).text(),"abc");
assert.equal((await call("DELETE")).status,200);
assert.equal(objects.size,0);
console.log("Media proxy checks passed");
