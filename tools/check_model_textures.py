#!/usr/bin/env python3
"""Static texture check of built model packs: tools/check_model_textures.py <pack dist dir>...

Fails when a glTF/GLB names an image or buffer the pack does not ship, ships it in fewer download groups than the model, or a
polyhaven/sketchfab model has no base colour texture. It reads the files, not the loaded materials.
"""
import json,sys,struct,os,posixpath,collections,urllib.parse
bad=0
for d in sys.argv[1:]:
    t=d
    m=json.load(open(d+"/manifest.json"))
    files={f["path"]:f for f in m["files"]}
    def read(f,n=-1):
        h=f["sha256"]
        for p in (f"{d}/objects/{h[:2]}/{h}",f"{d}/objects/{h}"):
            if os.path.exists(p):
                with open(p,"rb") as o: return o.read(n)
        return None
    res=collections.defaultdict(list); n=0
    for path,f in files.items():
        if not path.endswith((".gltf",".glb")): continue
        n+=1
        if path.endswith(".glb"):
            b=read(f)
            if b is None: res["no-object"].append(path); continue
            L=struct.unpack("<I",b[12:16])[0]; g=json.loads(b[20:20+L])
        else:
            b=read(f)
            if b is None: res["no-object"].append(path); continue
            g=json.loads(b)
        base=posixpath.dirname(path)
        for r in g.get("images",[])+g.get("buffers",[]):
            u=r.get("uri")
            if not u or u.startswith("data:"): continue
            q=posixpath.normpath(posixpath.join(base,urllib.parse.unquote(u)))
            if q not in files: res["missing-uri"].append((path,u))
            elif not set(f.get("groups",[]))<=set(files[q].get("groups",[])): res["group-gap"].append((path,u,sorted(set(f["groups"])-set(files[q].get("groups",[])))))
        tex=any("baseColorTexture" in x.get("pbrMetallicRoughness",{}) or "diffuseTexture" in x.get("extensions",{}).get("KHR_materials_pbrSpecularGlossiness",{}) for x in g.get("materials",[]))
        name=posixpath.basename(base)
        if not tex and ("/polyhaven/" in path or "/sketchfab/" in path): res["no-basecolor-tex"].append(path)
    print("==",t,"models",n,{k:len(v) for k,v in res.items()})
    for k,v in res.items():
        for x in v[:8]: print("  ",k,x)
    bad+=sum(len(v) for v in res.values())+(n==0)
sys.exit(1 if bad else 0)
