#!/usr/bin/env python3
"""Generates the config variants from one graph definition, so they cannot drift apart."""
import sys,os
D=os.path.dirname(os.path.abspath(__file__))
g=lambda db:f'{10**(db/20):.5g}'
#        hp Hz, 400Hz dB, 3k dB, comp on, limiter input gain dB
P={'mild':(100,-2,3,0,8),'tv':(110,-2,4,0,13),'night':(120,-2,4,1,0)}
CEIL=-3.25   # dBFS; ChromeOS caps this speaker at the same level
def params(p):
    hp,mud,pres,comp,ig=P[p]; o=[]
    for c in 'LR': o+=[(f'hp1{c}:Freq',hp),(f'hp2{c}:Freq',hp),(f'mud{c}:Gain',mud),(f'pres{c}:Gain',pres)]
    return o+[('comp:Bypass',1-comp),('lim:Input gain (G)',g(ig)),('lim:Bypass',0)]
def graph(p,ind):
    hp,mud,pres,comp,ig=P[p]; L=[]
    n=L.append
    n('nodes = [')
    for c in 'LR':
        n(f'  {{ type = builtin name = hp1{c}  label = bq_highpass control = {{ "Freq" = {hp} "Q" = 0.541 }} }}')
        n(f'  {{ type = builtin name = hp2{c}  label = bq_highpass control = {{ "Freq" = {hp} "Q" = 1.307 }} }}')
        n(f'  {{ type = builtin name = mud{c}  label = bq_peaking  control = {{ "Freq" = 400 "Q" = 0.8 "Gain" = {mud} }} }}')
        n(f'  {{ type = builtin name = pres{c} label = bq_peaking  control = {{ "Freq" = 3000 "Q" = 0.6 "Gain" = {pres} }} }}')
    n('  { type = ladspa name = comp plugin = lsp-plugins-ladspa label = "http://lsp-plug.in/plugins/ladspa/compressor_stereo"')
    n('    control = {'); 
    for k,v in (('Bypass',1-comp),('Compression mode',0),('Sidechain mode',1),('Sidechain reactivity (ms)',10),('High-pass filter mode',2),('High-pass filter frequency (Hz)',200),
        ('Attack threshold (G)',g(-34)),('Ratio',3),('Knee (G)',g(-6)),('Attack time (ms)',20),('Release threshold (G)',0),('Release time (ms)',300),('Makeup gain (G)',g(17)),
        *((f'{a} visibility {s}',0) for a in('Sidechain level','Envelope level','Gain reduction','Input level','Output level') for s in('Left','Right'))): n(f'      "{k}" = {v}')
    n('    } }')
    n('  { type = ladspa name = lim plugin = lsp-plugins-ladspa label = "http://lsp-plug.in/plugins/ladspa/limiter_stereo"')
    n('    control = {')
    for k,v in (('Input gain (G)',g(ig)),('Threshold (G)',g(CEIL)),('Gain boost',0),('Lookahead (ms)',5),('Attack time (ms)',5),('Release time (ms)',10),('Oversampling',21),
        ('Automatic level regulation',1),('Automatic level regulation attack time (ms)',50),('Automatic level regulation release time (ms)',500),('Operating mode',0),('Knee level (G)',1),('Knee smooth (dB)',-5),('Stereo linking (%)',100),
        *((f'{a} graph visibility {s}',0) for a in('Input','Output','Sidechain','Gain') for s in('Left','Right'))): n(f'      "{k}" = {v}')
    n('    } }'); n(']'); n('links = [')
    for c in 'LR':
        s={'L':'Input L','R':'Input R'}[c]; o={'L':'Output L','R':'Output R'}[c]
        for a,b in((f'hp1{c}:Out',f'hp2{c}:In'),(f'hp2{c}:Out',f'mud{c}:In'),(f'mud{c}:Out',f'pres{c}:In'),(f'pres{c}:Out',f'comp:{s}'),(f'comp:{o}',f'lim:{s}')): n(f'  {{ output = "{a}" input = "{b}" }}')
    n(']'); n('inputs  = [ "hp1L:In" "hp1R:In" ]'); n('outputs = [ "lim:Output L" "lim:Output R" ]')
    return '\n'.join(' '*ind+l for l in L)
SPK='alsa_output.platform-sound.HiFi__Speaker__sink'
A=f'''# WirePlumber 0.5.21: attach the speaker DSP inside the speaker node (audioconvert filter-graph).
# Install as ~/.config/wireplumber/wireplumber.conf.d/60-speaker-dsp.conf ; needs lsp-plugins-ladspa.
# User volume is applied after this graph. Headphones/HDMI/DP nodes do not match and stay untouched.
node.filter-graph.rules = [
  {{
    matches = [ {{ node.name = "{SPK}" }} ]
    actions = {{
      create-filter-graph = [
        {{
{graph('tv',10)}
        }}
      ]
    }}
  }}
]
'''
B=f'''# PipeWire filter-chain as a WirePlumber smart filter in front of the speaker sink.
# Install as ~/.config/pipewire/filter-chain.conf.d/60-speaker-dsp.conf and enable filter-chain.service.
context.modules = [
  {{ name = libpipewire-module-filter-chain
    args = {{
      node.name = "speaker-dsp" node.description = "Speaker DSP" media.name = "Speaker DSP"
      audio.channels = 2 audio.position = [ FL FR ]
      filter.graph = {{
{graph('tv',8)}
      }}
      capture.props = {{
        media.class = Audio/Sink
        filter.smart = true
        filter.smart.name = "speaker-dsp"
        filter.smart.target = {{ node.name = "{SPK}" }}
      }}
      playback.props = {{ node.passive = true media.role = "DSP" }}
    }}
  }}
]
'''
os.makedirs(D+'/wireplumber.conf.d',exist_ok=True); os.makedirs(D+'/filter-chain.conf.d',exist_ok=True)
open(D+'/wireplumber.conf.d/60-speaker-dsp.conf','w').write(A); open(D+'/filter-chain.conf.d/60-speaker-dsp.conf','w').write(B)
case='\n'.join(f"  {p}) set_params '"+' '.join(f'"{k}" {v}' for k,v in params(p))+"' ;;" for p in P)
open(D+'/speaker-dsp','w').write(f'''#!/bin/bash
# speaker-dsp mild|tv|night|off  - switch the running speaker DSP live (until the node is recreated)
set -eu
node={SPK}
id=$(pw-dump | jq -r --arg n "$node" '.[]|select(.info.props["node.name"]==$n)|.id' | head -1)
[ -n "$id" ] || {{ echo "speaker node not found" >&2; exit 1; }}
set_params() {{ pw-cli set-param "$id" Props "{{ params = [ $1 ] }}" >/dev/null; }}
case "${{1:-}}" in
{case}
  off) set_params '{' '.join(f'"{k}" {v}' for k,v in [(f"{n}{c}:Freq",10) for c in "LR" for n in ("hp1","hp2")]+[(f"{n}{c}:Gain",0) for c in "LR" for n in ("mud","pres")]+[("comp:Bypass",1),("lim:Bypass",1)])}' ;;
  *) echo "usage: speaker-dsp mild|tv|night|off" >&2; exit 2 ;;
esac
''')
os.chmod(D+'/speaker-dsp',0o755)
