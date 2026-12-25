// Name and time zone: who may change them, and when the scheduled jobs run in different places.
import {makeDb,as,OWNER,OTHER} from "./db.mjs";
const db=await makeDb();
let n=0,bad=0; const ok=(name,c,x)=>{n++;if(!c){bad++;console.log("FAIL",name,x??"");}};
const save=(uid,name,tz,url="https://abc.supabase.co")=>as(db,"authenticated",uid,t=>t.query("select public.save_brain_settings($1,$2,$3)",[name,tz,url]));
const fails=async p=>{try{await p;return false;}catch{return true;}};
const row=async()=>(await db.query("select app_name,time_zone from public.brain_settings")).rows[0];
ok("starts neutral",JSON.stringify(await row())==='{"app_name":"BrainOS","time_zone":"UTC"}',await row());
ok("somebody else can not change it",await fails(save(OTHER,"Hacked","UTC")));
ok("signed out can not change it",await fails(as(db,"anon",null,t=>t.query("select public.save_brain_settings('x','UTC','')"))));
ok("no direct writes",await fails(as(db,"authenticated",OWNER,t=>t.query("update public.brain_settings set app_name='x'"))));
ok("signed out can not read it",await fails(as(db,"anon",null,t=>t.query("select * from public.brain_settings"))));
ok("a wrong time zone is refused",await fails(save(OWNER,"Acme","Mars/Base")));
ok("a strange project address is refused",await fails(save(OWNER,"Acme","UTC","https://abc.supabase.co/evil"))&&await fails(save(OWNER,"Acme","UTC","http://example.com")));
ok("an empty name is refused",await fails(save(OWNER,"  ","UTC")));
await save(OWNER," Acme Brain ","America/New_York");
ok("the owner's settings are saved",JSON.stringify(await row())==='{"app_name":"Acme Brain","time_zone":"America/New_York"}',await row());
await as(db,"authenticated",OWNER,t=>t.query("select public.install_starter_team()"));
const old=(await db.query("select count(*)::int c from public.agents where 'BrainOS'=any(tools)")).rows[0].c, own=(await db.query("select count(*)::int c from public.agents where 'Acme Brain'=any(tools)")).rows[0].c;
ok("the starter team uses the chosen name",old===0&&own>0,{old,own});
// Your name in the settings file, and "This is me": action items under that name become tasks, saved calls included.
{const q=(s,p)=>as(db,"authenticated",OWNER,async t=>(await t.query(s,p)).rows), n=async()=>(await q("select title,status from public.tasks order by title"));
 await q("insert into public.sources(type,content_hash) values('call','h1')");
 await q(`insert into public.calls(source_id,action_items) select id,'[{"id":"1","text":"Send offer","owner":"Sam"},{"id":"2","text":"Pay","owner":"Ana"},{"id":"3","text":"Old one","owner":"SAMUEL ","done":true},{"id":"4","text":"Book room","owner":"Samuel"}]' from public.sources`);
 ok("other people's items are no tasks",(await n()).length===0,await n());
 await as(db,"authenticated",OWNER,t=>t.query("select public.save_brain_settings('Acme Brain','America/New_York','https://abc.supabase.co',' sam ')"));
 ok("the name in the settings means me",JSON.stringify(await n())==='[{"title":"Send offer","status":"todo"}]',await n());
 await q("update public.tasks set status='in_progress'");
 await q("insert into public.owner_aliases(owner_id,alias) values($1,'Samuel')",[OWNER]);
 ok("This is me creates the missing tasks",JSON.stringify(await n())==='[{"title":"Book room","status":"todo"},{"title":"Old one","status":"done"},{"title":"Send offer","status":"in_progress"}]',await n());
 await as(db,"authenticated",OWNER,t=>t.query("select public.save_brain_settings('Acme Brain','America/New_York','https://abc.supabase.co','sam')"));
 ok("saving again adds nothing",(await n()).length===3&&(await q("select count(*)::int c from public.owner_aliases"))[0].c===3);
 await q(`insert into public.sources(type,content_hash) values('call','h2')`); await q(`insert into public.calls(source_id,action_items) select id,'[{"id":"9","text":"New one","owner":"Sam"}]' from public.sources where content_hash='h2'`);
 ok("new calls work as before",(await n()).some(t=>t.title==="New one"));}
// Jobs without an address stop with a clear error instead of calling anybody.
{const was=(await db.query("select project_url u from public.brain_settings")).rows[0].u; await db.exec("update public.brain_settings set project_url=''");
 let m="";try{await db.query("select private.run_nightly_update(true)");}catch(e){m=e.message;} ok("jobs need the project address",/project address is missing/.test(m),m);
 await db.query("update public.brain_settings set project_url=$1",[was]); ok("jobs run with it",!(await fails(db.query("select private.run_nightly_update(true)"))));}
// Run the real guards for every hour of a year: move the clock, count what gets through.
await db.exec("create schema clock; create table clock.t(at timestamptz); insert into clock.t values(now()); create table clock.ran(fn text, at timestamptz); create function clock.now() returns timestamptz language sql as 'select at from clock.t'; create or replace function private.invoke_edge_function(fn text, body jsonb default '{}', timeout_ms int default 1) returns bigint language sql as $$insert into clock.ran select coalesce(body->>'task','nightly'), clock.now() returning 1::bigint$$;");
for(const f of ["run_nightly_update","run_weekly_review"]){const d=(await db.query("select pg_get_functiondef(('private.'||$1)::regproc) d",[f])).rows[0].d;await db.exec(d.replaceAll("now()","clock.now()"));}
for(const tz of ["Europe/Belgrade","America/New_York","Asia/Kolkata","Australia/Sydney","UTC"]){
 await db.query("update public.brain_settings set time_zone=$1",[tz]); await db.exec("truncate clock.ran");
 await db.exec("do $$ declare h timestamptz; begin for h in select generate_series('2027-01-04 00:00+00'::timestamptz,'2028-01-02 23:00+00','1 hour') loop update clock.t set at=h; perform private.run_nightly_update(); perform private.run_weekly_review(); end loop; end $$");
 const r=(await db.query("select fn,count(*)::int c,count(distinct (at at time zone $1)::date)::int d from clock.ran group by fn order by fn",[tz])).rows;
 const g=Object.fromEntries(r.map(x=>[x.fn,x]));
 ok(tz+": once every night",g.nightly?.c===g.nightly?.d&&Math.abs(g.nightly.c-364)<=1,r);
 ok(tz+": once every Monday",g.weekly_review?.c===g.weekly_review?.d&&Math.abs(g.weekly_review.c-52)<=1,r);
}
console.log(`${n} checks, ${bad} failed`); process.exit(bad?1:0);
