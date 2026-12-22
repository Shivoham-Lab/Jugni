import cloudinary from "npm:cloudinary@2.8.0";
import { media } from "./media.mjs";

Deno.serve((req: Request) => media(req, cloudinary.v2.utils, {
  project: Deno.env.get("SUPABASE_URL"),
  key: Deno.env.get("SUPABASE_ANON_KEY"),
  cloud_name: Deno.env.get("CLOUDINARY_CLOUD_NAME"),
  api_key: Deno.env.get("CLOUDINARY_API_KEY"),
  api_secret: Deno.env.get("CLOUDINARY_API_SECRET"),
}));
