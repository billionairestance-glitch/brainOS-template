// Runs every test twice: on the permissions new Supabase projects start with, and on those of projects from before May 2026.
import {spawnSync} from "node:child_process";
let bad=0;
for(const SUPABASE_DEFAULTS of ["new","old"]){
 console.log(`${SUPABASE_DEFAULTS} projects`);
 for(const f of ["owner.mjs","settings.mjs","delete.mjs","agents-rules.mjs","agents-mcp.mjs"]) bad+=spawnSync(process.execPath,[f],{stdio:"inherit",cwd:import.meta.dirname,env:{...process.env,SUPABASE_DEFAULTS}}).status===0?0:1;
}
process.exit(bad?1:0);
