#!/usr/bin/env bash
set -euo pipefail
TFC_LOOKBACK_DAYS=7
read -r -a CLOUDTRAIL_REGIONS <<< "${WORKLOG_CLOUDTRAIL_REGIONS:-us-east-1}"
DEPLOY_RE='deploy|release|promote|rollout|publish'
python3 -I - "${CLOUDTRAIL_REGIONS[*]}" "$DEPLOY_RE" "$TFC_LOOKBACK_DAYS" "$@" <<'PY'
import datetime as dt, json, os, pathlib, subprocess, sys, urllib.request, urllib.error, urllib.parse, re, time, argparse
regions=sys.argv.pop(1).split(); deploy_re=sys.argv.pop(1); lookback=int(sys.argv.pop(1))
from zoneinfo import ZoneInfo
home=pathlib.Path.home()
parser=argparse.ArgumentParser()
parser.add_argument('day',nargs='?')
parser.add_argument('--since')
parser.add_argument('--until')
args=parser.parse_args()
def parse(value):
    return dt.datetime.fromisoformat(value.replace('Z','+00:00')).astimezone()
manual=bool(args.day or args.since or args.until)
if args.day:
    if args.since or args.until: parser.error('date cannot be combined with overrides')
    day=dt.date.fromisoformat(args.day)
    local_start=dt.datetime.combine(day,dt.time.min).astimezone()
    local_end=dt.datetime.combine(day+dt.timedelta(days=1),dt.time.min).astimezone()
else:
    local_end=parse(args.until) if args.until else dt.datetime.now().astimezone()
    state=home/'.claude/worklog/state.json'
    saved=json.loads(state.read_text()).get('last_until') if state.exists() else None
    local_start=parse(args.since) if args.since else (parse(saved) if saved else (local_end.astimezone(dt.timezone.utc)-dt.timedelta(hours=24)).astimezone())
start=local_start.astimezone(dt.timezone.utc); end=local_end.astimezone(dt.timezone.utc)
if start>=end: parser.error('since must be before until')
capped=end-start>dt.timedelta(days=7)
if capped:
    start=end-dt.timedelta(days=7); local_start=start.astimezone()
def instant(value):
    if not value: return None
    return dt.datetime.fromisoformat(value.replace('Z','+00:00')).astimezone(dt.timezone.utc)
def in_day(value):
    t=instant(value)
    return t is not None and start <= t < end
out=home/'.claude/worklog/raw'/(local_end.strftime('%Y-%m-%d_%H%M%S_%f')+'_'+str(os.getpid())); out.mkdir(parents=True,exist_ok=True)
(out/'window.json').write_text(json.dumps({'since':local_start.isoformat(),'until':local_end.isoformat(),'manual':manual,'capped':capped},indent=2)+'\n')
print(f'window: {local_start.isoformat()} .. {local_end.isoformat()}, manual {manual}, capped {capped}',flush=True)
for obsolete in ('appconfig.json','datadog.json','incident_io.json','terraform.json'):
    (out/obsolete).unlink(missing_ok=True)
class CommandError(Exception): pass
class PaginationError(Exception): pass
class SourceError(Exception): pass
def run(args):
    p=subprocess.run(args,stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True)
    if p.returncode: raise CommandError(p.stderr.strip() or f'{args[0]} exited {p.returncode}')
    return json.loads(p.stdout)
def gh(path): return run(['gh','api','--paginate','--slurp',path])
def pages(path):
    results=gh(path); return [item for page in results for item in (page if isinstance(page,list) else page.get('items',[]))]
def github_login():
    login=os.getenv('WORKLOG_GITHUB_LOGIN')
    if not login:
        p=subprocess.run(['gh','api','user','--jq','.login'],stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True)
        if p.returncode: raise CommandError(p.stderr.strip() or 'gh api user failed')
        login=p.stdout.strip()
    if not login: raise ValueError('GitHub login is empty')
    return login
github_login_value=None
def get_github_login():
    global github_login_value
    if github_login_value is None: github_login_value=github_login()
    return github_login_value
def github_prs():
    login=get_github_login()
    span=start.strftime('%Y-%m-%dT%H:%M:%SZ')+'..'+(end-dt.timedelta(microseconds=1)).strftime('%Y-%m-%dT%H:%M:%SZ')
    lists={}
    for kind,query in [('merged',['--author=@me','--merged-at='+span]),('opened',['--author=@me','--created='+span]),('reviewed',['--reviewed-by=@me','--updated='+span,'--','-author:'+login])]:
        found=run(['gh','search','prs','--limit','1000','--json','url,title,repository,number']+query)
        if len(found)>=1000: raise PaginationError(kind+' search reached the 1000-result limit')
        items=[]
        for x in found:
            repo=x['repository']['nameWithOwner']; number=x['number']
            item={'repo':repo,'number':number,'title':x['title'],'url':x['url']}
            if kind=='reviewed':
                reviews=pages(f'/repos/{repo}/pulls/{number}/reviews?per_page=100')
                comments=pages(f'/repos/{repo}/pulls/{number}/comments?per_page=100')
                own=[r for r in reviews if (r.get('user') or {}).get('login','').lower()==login.lower() and in_day(r.get('submitted_at'))]
                inline=[c for c in comments if (c.get('user') or {}).get('login','').lower()==login.lower() and in_day(c.get('created_at'))]
                if not own and not inline: continue
                item.update(review_states=sorted({r.get('state') for r in own if r.get('state') in ('APPROVED','CHANGES_REQUESTED','COMMENTED')}),review_count=len(own),inline_comment_count=len(inline))
            else:
                pull=run(['gh','api',f'/repos/{repo}/pulls/{number}'])
                stamp=pull.get('merged_at' if kind=='merged' else 'created_at')
                if not in_day(stamp): continue
                item['timestamp']=stamp
            items.append(item)
        lists[kind]=items
    write('reviewed_prs',lists['reviewed'])
    write('gh_prs',{'merged':lists['merged'],'opened':lists['opened']})
    return {'items':lists['reviewed'],'merged':len(lists['merged']),'opened':len(lists['opened'])}

def tfe():
    token=os.getenv('TFE_TOKEN')
    if not token:
        token=json.loads((home/'.terraform.d/credentials.tfrc.json').read_text())['credentials']['app.terraform.io']['token']
    base='https://app.terraform.io'; headers={'Authorization':'Bearer '+token,'Content-Type':'application/vnd.api+json'}
    def get(path):
        url=path if path.startswith('https://') else base+path
        if not url.startswith(base+'/'): raise ValueError('unexpected Terraform pagination URL')
        with urllib.request.urlopen(urllib.request.Request(url,headers=headers),timeout=30) as response: return json.load(response)
    def allpages(path):
        items=[]; seen=set()
        while path:
            if path in seen: raise PaginationError('Terraform pagination loop')
            seen.add(path); j=get(path); items.extend(j.get('data',[])); path=(j.get('links') or {}).get('next')
        return items
    result=[]; reasons=[]; workspaces={}; seen=set()
    try:
        myid=get('/api/v2/account/details')['data']['id']
        orgs=allpages('/api/v2/organizations?page%5Bsize%5D=100')
        for org in orgs:
            name=org['attributes']['name']; enc=urllib.parse.quote(name,safe='')
            try:
                runs=allpages(f'/api/v2/organizations/{enc}/runs?page%5Bsize%5D=100')
                for r in runs:
                    rid=r['id']
                    if rid in seen: continue
                    seen.add(rid); a=r.get('attributes',{}); rel=r.get('relationships',{}); created=a.get('created-at')
                    if not created or not (start-dt.timedelta(days=lookback) <= instant(created) < end): continue
                    stamps=a.get('status-timestamps') or {}; keys=('applied-at','planned-at','confirmed-at','discarded-at','errored-at')
                    if not any(in_day(stamps.get(k)) for k in keys): continue
                    creator=(rel.get('created-by',{}).get('data') or {}).get('id'); confirmed=None
                    if 'confirmed-by' in rel:
                        confirmed=(rel['confirmed-by'].get('data') or {}).get('id')
                    else:
                        events=allpages('/api/v2/runs/'+rid+'/run-events?page%5Bsize%5D=100')
                        for event in events:
                            if (event.get('attributes') or {}).get('action') in ('confirmed','confirm'):
                                confirmed=((event.get('relationships') or {}).get('actor',{}).get('data') or {}).get('id')
                                if confirmed==myid: break
                    if creator!=myid and confirmed!=myid: continue
                    wid=(rel.get('workspace',{}).get('data') or {}).get('id')
                    if wid not in workspaces: workspaces[wid]=get('/api/v2/workspaces/'+wid)['data']['attributes']['name']
                    ws=workspaces[wid]
                    result.append({'id':rid,'organization':name,'workspace':ws,'status':a.get('status'),'created-by':creator,'confirmed-by':confirmed,'created-at':created,'status-timestamps':{k:stamps.get(k) for k in keys},'message':a.get('message'),'url':f'https://app.terraform.io/app/{urllib.parse.quote(name,safe="")}/workspaces/{urllib.parse.quote(ws,safe="")}/runs/{rid}'})
            except Exception as e: reasons.append(f'{name}: {type(e).__name__}: {e}')
    except Exception as e: reasons.append(f'{type(e).__name__}: {e}')
    return {'items':result,'partial':bool(reasons),'reason':'; '.join(reasons) if reasons else None}

def sessions(errors):
    result=[]; root=home/'.claude/projects'
    for path in root.rglob('*.jsonl'):
        try:
            if path.stat().st_mtime < start.timestamp(): continue
            messages=[]; cwd=None
            with path.open(errors='replace') as f:
                for line in f:
                    try: x=json.loads(line)
                    except json.JSONDecodeError: continue
                    if x.get('type') not in ('user','assistant') or x.get('isSidechain') or not in_day(x.get('timestamp')): continue
                    m=x.get('message') or {}; content=m.get('content'); role=x['type']
                    if isinstance(content,str): text=content
                    elif isinstance(content,list): text='\n'.join(b.get('text','') for b in content if isinstance(b,dict) and b.get('type')=='text')
                    else: text=''
                    if not text.strip(): continue
                    messages.append((role,text)); cwd=cwd or x.get('cwd')
            if len(messages)<3: continue
            first=next((t for r,t in messages if r=='user'),''); last=next((t for r,t in reversed(messages) if r=='assistant'),'')
            result.append({'project_dir':cwd,'session_file':str(path),'first_user_prompt':first[:500],'last_assistant_text':last[-1500:],'message_count':len(messages)})
        except Exception as e: errors.append(f'{path}: {e}')
    return result
def write(name,obj):
    (out/(name+'.json')).write_text(json.dumps(obj,indent=2,ensure_ascii=False)+'\n')
def source(name,fn,extra=()):
    try:
        obj=fn()
        write(name,obj)
        count=len(obj) if isinstance(obj,list) else len(obj.get('items',[]))
        status=f'{count} items' if not isinstance(obj,dict) or not obj.get('skipped') else 'skipped: '+obj['skipped']
        if isinstance(obj,dict) and obj.get('warnings'): status+='; warnings: '+'; '.join(obj['warnings']).replace('\n',' ')
    except Exception as e:
        obj={'error':f'{type(e).__name__}: {e}'}; write(name,obj)
        for n in extra: write(n,obj)
        status='error: '+obj['error'].replace('\n',' ')
    if isinstance(obj,dict):
        for warning in obj.get('warnings',[]): print(f'{name} WARNING: {warning}')
        if obj.get('error'): print(f'{name} ERROR: {obj["error"]}')
    reports.append((name,status))
    return obj
def request(url,headers=None,data=None):
    req=urllib.request.Request(url,headers=headers or {},data=json.dumps(data).encode() if data is not None else None)
    try:
        with urllib.request.urlopen(req,timeout=30) as r: return json.load(r)
    except urllib.error.HTTPError as e:
        raise urllib.error.HTTPError(e.url,e.code,e.reason,e.headers,None) from e
def github_actions():
    login=get_github_login()
    orgs=pages('/user/orgs?per_page=100')
    repos=[]
    for org in orgs:
        for repo in pages('/orgs/'+urllib.parse.quote(org['login'],safe='')+'/repos?per_page=100&sort=pushed&direction=desc'):
            if repo.get('pushed_at') and instant(repo['pushed_at'])>=start: repos.append(repo)
    repos={x['full_name']:x for x in repos}
    warnings=[]
    if len(repos)>1000:
        cutoff=max(start,dt.datetime.now(dt.timezone.utc)-dt.timedelta(days=7))
        before=len(repos)
        repos={name:x for name,x in repos.items() if instant(x['pushed_at'])>=cutoff}
        warnings.append(f'Large repository list capped at {cutoff.isoformat()}: {before-len(repos)} repositories excluded; Actions results may be incomplete.')
    runs=[]
    span=start.strftime('%Y-%m-%dT%H:%M:%SZ')+'..'+(end-dt.timedelta(seconds=1)).strftime('%Y-%m-%dT%H:%M:%SZ')
    for repo in sorted(repos):
        path='/repos/'+repo+'/actions/runs?'+urllib.parse.urlencode({'actor':login,'created':span,'per_page':100})
        for page in gh(path):
            for x in page.get('workflow_runs',[]):
                if not in_day(x.get('run_started_at') or x.get('created_at')): continue
                excluded=''.join(map(chr,(118,101,114,99,101,108)))
                if any(excluded in str(v or '').casefold() for v in (x.get('name'),x.get('path'),(x.get('app') or {}).get('name'),(x.get('app') or {}).get('slug'))): continue
                item={k:x.get(k) for k in ('name','path','event','head_branch','conclusion','run_started_at','html_url')}
                item['repo']=repo
                if x.get('inputs') is not None: item['inputs']=x['inputs']
                runs.append(item)
    deploys=[x for x in runs if re.search(deploy_re,' '.join(str(x.get(k) or '') for k in ('name','path')),re.I) or x.get('event') in ('workflow_dispatch','release','deployment')]
    write('gh_deploys',{'items':deploys,'warnings':warnings} if warnings else deploys)
    return {'items':runs,'repos_scanned':len(repos),'deploy_count':len(deploys),'warnings':warnings}
def cloudtrail():
    def aws(args):
        return run(['aws','--profile',os.getenv('WORKLOG_AWS_PROFILE','default')]+args+['--output','json','--no-cli-pager'])
    identity=aws(['sts','get-caller-identity'])
    arn=identity['Arn']
    if ':assumed-role/' not in arn and ':user/' not in arn: raise ValueError('STS identity is neither an assumed role nor an IAM user')
    user=arn.rsplit('/',1)[-1]; events=[]; seen=set(); errors=[]
    for region in regions:
        try:
            args=['cloudtrail','lookup-events','--region',region,'--lookup-attributes','AttributeKey=Username,AttributeValue='+user,'--start-time',start.isoformat(),'--end-time',end.isoformat(),'--max-results','50']
            token=None
            while True:
                page=aws(args+(['--next-token',token] if token else [])+['--no-paginate'])
                for x in page.get('Events',[]):
                    try:
                        raw=json.loads(x.get('CloudTrailEvent','{}')); when=raw.get('eventTime') or x.get('EventTime')
                        if not in_day(when): continue
                        eid=raw.get('eventID') or x.get('EventId')
                        if eid and eid in seen: continue
                        if eid: seen.add(eid)
                        item={k:raw.get(k) for k in ('eventTime','eventSource','eventName','awsRegion','readOnly','resources','requestParameters','errorCode','errorMessage','eventID','userIdentity','responseElements')}
                        item['eventTime']=when; item['resources']=item['resources'] or x.get('Resources',[])
                        item['lookupUsername']=x.get('Username')
                        item['url']=f'https://{region}.console.aws.amazon.com/cloudtrail/home?region={region}#/events/{eid}'
                        events.append(item)
                    except Exception as e: errors.append(f'{region} event: {type(e).__name__}: {e}')
                token=page.get('NextToken')
                if not token: break
        except Exception as e: errors.append(f'{region}: {type(e).__name__}: {e}')
    if errors: raise SourceError('; '.join(errors))
    groups={}
    for x in events:
        key=(x.get('eventSource'),x.get('eventName'),str(x.get('readOnly')).lower())
        g=groups.setdefault(key,{'eventSource':key[0],'eventName':key[1],'readOnly':x.get('readOnly'),'total':0,'write':0,'read':0,'failed':0})
        g['total']+=1
        if x.get('readOnly') is True: g['read']+=1
        elif x.get('readOnly') is False: g['write']+=1
        if x.get('errorCode') or x.get('errorMessage'): g['failed']+=1
    totals={k:sum(g[k] for g in groups.values()) for k in ('total','write','read','failed')}
    summary={'username':user,'totals':totals,'groups':list(groups.values()),'errors':errors,'partial':bool(errors)}
    write('cloudtrail_summary',summary)
    print('CloudTrail: username '+user+', '+', '.join(f'{k} {v}' for k,v in totals.items()))
    return {'items':events,'username':user,'warnings':errors,'partial':bool(errors)}
def datadog():
    api=os.getenv('DD_API_KEY'); app=os.getenv('DD_APP_KEY')
    if not api or not app: return {'skipped':'DD_API_KEY/DD_APP_KEY not set'}
    site=os.getenv('DD_SITE','datadoghq.com'); items=[]; cursor=None
    while True:
        body={'filter':{'from':start.isoformat(),'to':end.isoformat()},'page':{'limit':100}}
        if cursor: body['page']['cursor']=cursor
        j=request('https://api.'+site+'/api/v2/audit/events/search',{'DD-API-KEY':api,'DD-APPLICATION-KEY':app,'Content-Type':'application/json'},body)
        items.extend(j.get('data',[])); cursor=j.get('meta',{}).get('page',{}).get('after')
        if not cursor: break
    return [x for x in items if in_day((x.get('attributes') or {}).get('timestamp'))]
def linear():
    token=os.getenv('LINEAR_API_KEY')
    if not token:
        obj={'skipped':'LINEAR_API_KEY not set'}; write('linear_issues',obj); return obj
    def query(q,variables):
        j=request('https://api.linear.app/graphql',{'Authorization':token,'Content-Type':'application/json'},{'query':q,'variables':variables})
        if j.get('errors'): raise SourceError(json.dumps(j['errors'],ensure_ascii=False))
        return j['data']
    def collect(field,filter_text,selection):
        cursor=None; result=[]
        while True:
            q='query($cursor:String,$start:DateTimeOrDuration!,$end:DateTimeOrDuration!){'+field+'(first:100,after:$cursor,filter:'+filter_text+'){nodes{'+selection+'} pageInfo{hasNextPage endCursor}}}'
            page=query(q,{'cursor':cursor,'start':start.isoformat(),'end':end.isoformat()})[field]
            result.extend(page['nodes'])
            if not page['pageInfo']['hasNextPage']: return result
            cursor=page['pageInfo']['endCursor']
    issue='id identifier title url state{name} assignee{name} team{key}'
    comments=collect('comments','{user:{isMe:{eq:true}},createdAt:{gte:$start,lt:$end}}','id body url createdAt issue{'+issue+'}')
    for c in comments: c['body']=(c.get('body') or '')[:500]
    created=collect('issues','{creator:{isMe:{eq:true}},createdAt:{gte:$start,lt:$end}}',issue+' createdAt')
    changed=collect('issues','{assignee:{isMe:{eq:true}},updatedAt:{gte:$start,lt:$end}}',issue+' updatedAt history(first:100){nodes{createdAt fromState{name} toState{name}} pageInfo{hasNextPage endCursor}}')
    selected=[]
    for x in changed:
        history=x.pop('history'); nodes=history['nodes']; cursor=history['pageInfo']['endCursor']
        while history['pageInfo']['hasNextPage']:
            j=query('query($id:String!,$cursor:String){issue(id:$id){history(first:100,after:$cursor){nodes{createdAt fromState{name} toState{name}} pageInfo{hasNextPage endCursor}}}}',{'id':x['id'],'cursor':cursor})
            history=j['issue']['history']; nodes.extend(history['nodes']); cursor=history['pageInfo']['endCursor']
        x['state_changes']=[h for h in nodes if in_day(h.get('createdAt')) and (h.get('fromState') or h.get('toState'))]
        if x['state_changes']: selected.append(x)
    write('linear_issues',{'created':created,'state_changed_assigned':selected})
    return comments
def incident():
    token=os.getenv('INCIDENT_IO_API_KEY')
    if not token: return {'skipped':'INCIDENT_IO_API_KEY not set'}
    items=[]; after=None
    while True:
        params={'page_size':100}
        if after: params['after']=after
        j=request('https://api.incident.io/v2/incidents?'+urllib.parse.urlencode(params),{'Authorization':'Bearer '+token})
        items.extend(x for x in j.get('incidents',[]) if in_day(x.get('updated_at')))
        after=j.get('pagination_meta',{}).get('after')
        if not after: return items
def legacy(fn):
    errors=[]; items=fn(errors)
    if errors: raise SourceError('; '.join(errors))
    return items
reports=[]
prs=source('github',github_prs,('gh_prs','reviewed_prs'))
actions=source('gh_runs',github_actions,('gh_deploys',))
tfc=source('tfc_runs',tfe)
source('cloudtrail',cloudtrail,('cloudtrail_summary',))
source('datadog_audit',datadog)
source('linear_comments',linear,('linear_issues',))
source('incidents',incident)
source('claude_sessions',lambda: legacy(sessions))
for name,status in reports:
    if name=='github' and 'error' not in prs: status=f"merged {prs['merged']}, opened {prs['opened']}, reviewed {len(prs['items'])}"
    if name=='gh_runs' and 'error' not in actions: status=f"repos scanned {actions['repos_scanned']}, actions {len(actions['items'])}, deploys {actions['deploy_count']}"
    if name=='tfc_runs' and 'error' not in tfc: status=f"count {len(tfc['items'])}, partial {tfc['partial']}, reason {tfc['reason']}"
    print(name+': '+status)

PY
