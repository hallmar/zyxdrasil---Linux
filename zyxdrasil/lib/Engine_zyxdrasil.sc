// Engine_zyxdrasil 
// based on the zyxdrasil engine


// Inherit methods from CroneEngine
Engine_zyxdrasil : CroneEngine {

    // zyxdrasil specific v0.1.0
    var buses;
    var syns;
    var nons; // notes on
    var voices; // track id -> List of its sounding voices, oldest first
    var locks; // voice -> IdentitySet of args a shortcode set for that note only
    var live; // track id -> the live values track_set sent last (arg -> value)
    var maxVoices; // per track; the oldest voice over this fades out in 20 ms
    var debug; // print per-note and per-change messages (engine command "debug")
    var bufs;
    var oscs;
    var mx;
    var bufsDelay;
    // LFOs (lib/lfo.lua): 4 per track, each writing the value of the arg it moves to a control bus
    var lfoGroup; // all of them, at the head of the server, so voices read this block's values
    var lfoGroups; // track id -> the group of its 4 (a note restarts them with one message)
    var lfoSyn; // track id -> its 4 LFO synths
    var lfoBus; // track id -> their 4 control buses
    var lfoArg; // track id -> the arg each moves (nil = off)
    var lfoLast; // track id -> per LFO [conv,center,mul], to give voices the plain value back
    var mxMakeup; // mx.synths voice -> dB added to its amp (alloc)
    var synkMakeup; // synk model 1-16 -> dB of makeup (alloc)
    var levelMakeup; // instrument -> dB of makeup, applied where its live volume is (alloc)
    var extSyns; // the external inputs of MIDI instruments (ext_on): stop_all leaves them running
    // zyxdrasil ^

    *new { arg context, doneCallback;
        ^super.new(context, doneCallback);
    }

    dbg {
        arg ... items;
        if (debug,{ items.postln; });
    }

    // a new voice for a track. Releasing voices count until they are freed; over maxVoices the
    // oldest one fades out in 20 ms. locked: the args a shortcode set for this note only.
    addVoice {
        arg id,syn,locked;
        var list;
        id=id.asString;
        if (voices.at(id).isNil,{
            voices.put(id,List.new);
        });
        list=voices.at(id);
        if (locked.notNil,{
            if (locked.size>0,{
                locks.put(syn,locked);
            });
        });
        syn.onFree({
            list.remove(syn);
            locks.removeAt(syn);
        });
        list.add(syn);
        while ({list.size>maxVoices},{
            var old=list.removeAt(0);
            locks.removeAt(old);
            old.set(\kill,1);
        });
    }

    // "lpf,pan" -> the set of args a shortcode locked for this note ("-" = none)
    lockSet {
        arg str;
        var set=IdentitySet.new;
        str=str.asString;
        if ((str!="-") && (str!=""),{
            str.split($,).do({ arg k; set.add(k.asSymbol); });
        });
        ^set
    }

    // a retrig hit starts after its note did: give it the track's current live values, except the
    // args its note locked and the ones each hit ramps itself
    withLive {
        arg id,args,locked;
        var l=live.at(id.asString);
        if (l.isNil,{
            ^args
        });
        args=args.copy;
        0.forBy(args.size-2,2,{ arg i;
            var k=args[i];
            if (k.isKindOf(Symbol) and: { l.at(k).notNil } and: { locked.includes(k).not } and: { [\amp,\rate,\sub].includes(k).not },{
                args[i+1]=l.at(k);
            });
        });
        ^args
    }

    // a new voice's args with the track's LFO buses on the args they move ("c<bus>": the voice reads
    // the bus from its first sample on), except the args its note's shortcodes locked
    withLfo {
        arg id,args,locked;
        var a=lfoArg.at(id.asString);
        var b=lfoBus.at(id.asString);
        var l=live.at(id.asString);
        // the flanger send has no note arg: a new voice takes the track's live value
        if (l.notNil and: { l.at(\sendflanger).notNil },{
            var found=false;
            args=args.copy;
            0.forBy(args.size-2,2,{ arg j;
                if (args[j]==\sendflanger,{
                    args[j+1]=l.at(\sendflanger);
                    found=true;
                });
            });
            if (found.not,{
                args=args++[\sendflanger,l.at(\sendflanger)];
            });
        });
        if (a.isNil,{
            ^args
        });
        args=args.copy;
        a.do({ arg k,i;
            if (k.notNil and: { locked.isNil or: { locked.includes(k).not } },{
                var m=("c"++b[i].index).asSymbol;
                var found=false;
                0.forBy(args.size-2,2,{ arg j;
                    if (args[j]==k,{
                        args[j+1]=m;
                        found=true;
                    });
                });
                if (found.not,{
                    args=args++[k,m];
                });
            });
        });
        ^args
    }

    // a note starts on a track: its LFOs in retrig, hold and once restart
    lfoTrig {
        arg id;
        var g=lfoGroups.at(id.asString);
        if (g.notNil,{
            g.set(\t_trig,1);
        });
    }

    // an LFO's centre as the engine arg's plain value: [conv,center,mul]
    lfoPlain {
        arg last;
        var v=last[1];
        if (last[0]==1,{ v=v.midicps; });
        if (last[0]==2,{ v=v.dbamp; });
        if (last[0]==3,{ v=v.midiratio; });
        ^v*last[2]
    }

    // fn on each of the track's voices whose note didn't lock arg k
    lfoVoices {
        arg id,k,fn;
        var list=voices.at(id.asString);
        if (list.notNil,{
            list.do({ arg syn;
                var l=locks.at(syn);
                if (l.isNil or: { l.includes(k).not },{
                    fn.value(syn);
                });
            });
        });
    }

    reverbOn {
        arg on; // on = 0 or 1
        var oldSyn = syns.at("reverb");
        this.dbg("reverbOn","reverb"++on.asInteger);
        syns.put("reverb", Synth.new("reverb"++on.asInteger, [
            out: buses.at("busCompressible"),
            outsc: buses.at("busCompressing"),
            outnsc: buses.at("busNotCompressible"),
            compressible: 1,
            compressing: 0,
            in: buses.at("busReverb"), gate: 0], syns.at("flanger") ? syns.at("main"), \addBefore));
        NodeWatcher.register(syns.at("reverb"));
        if (oldSyn.notNil,{
            oldSyn.free;
        });
    }

    // the flanger runs while a track sends to it: off fades it out, then it pauses itself
    flangerOn {
        arg on;
        var syn=syns.at("flanger");
        this.dbg("flangerOn",on);
        if (syn.notNil,{
            if (on>0,{
                syn.set(\gate,1);
                syn.run(true);
            },{
                syn.set(\gate,0);
            });
        });
    }

    alloc {
        // zyxdrasil specific v0.0.1
        var s=context.server;
        var bilunOff,bilunLen,bilunBits,bilunData,percOut,percNote,annadWave;
        var synkIntervals,synkInterval,synkBlep,synkVarSaw,synkSync,synkTriple,synkSub,synkFmHz,synkModels;


        // mx.synths came from a script that sat them 10-30 dB under everything else, each voice by a
        // different amount. This brings each one to about -18 dB RMS (passersby's and bigbass's level),
        // peaks no higher than -3 dB: measured offline at C3 and C4, 1 s notes, default settings
        // (mdapiano and dreadpiano play each note a little differently: from 8 renders each, kept
        // under -3 dB at their loudest).
        mxMakeup = Dictionary.newFrom([
            \polyperc,5.5, \synthy,11.5, \casio,5, \icarus,11.5, \epiano,11, \toshiya,-1,
            \malone,16, \kalimba,5, \mdapiano,19, \dreadpiano,-3, \aaaaaa,21, \triangles,6.5,
            \bigbass,-3, \supersaw,9
        ]);

        // the same for the other synths: each at its defaults through the whole engine, rendered and
        // measured as loudness meters do (K-weighted, the loudest 400 ms; the plucked and struck ones by
        // their loudest 100 ms), then brought to where the mx.synths voices sit (about -17 LUFS at 0 dB).
        // Before: zassersby 16 dB under (brought up 12: its attack peaks high), einradda 10, thrir 5, hringir about 5 (its noise burst makes each
        // note a few dB different, and it rises with the pitch), trom 1.5; synk from -11.7 (fm) to -24.5
        // (swarm). bilun measured level with them but its clicks peak 5 dB over everything else, and it
        // is heard as loud: 4 dB down. The makeup is a plain gain where the voice's live volume is, after
        // everything that shapes the sound, so a volume that much lower gives the sound of before
        // exactly: lib/instrument.lua does that to an instrument saved before this (LEVEL). The same
        // numbers are in lib/instrument_schema.lua (Schema.level_makeup): change both.
        // oilcan is left: its volume drives its saturation, so its level is part of its sound.
        synkMakeup = [2.5,-2.5,7,0,5.5,-2.5,0.5,4,-0.5,-3.5,-5,-3,7.5,-5.5,-3,-2.5];
        levelMakeup = (einradda: 10, zassersby: 12, thrir: 5, trom: 1.5, hringir: 3, bilun: -4);

        buses = Dictionary.new();
        syns = Dictionary.new();
        bufs = Dictionary.new();
        oscs = Dictionary.new();
        voices = Dictionary.new();
        locks = IdentityDictionary.new();
        live = Dictionary.new();
        lfoGroups = Dictionary.new();
        lfoSyn = Dictionary.new();
        lfoBus = Dictionary.new();
        lfoArg = Dictionary.new();
        lfoLast = Dictionary.new();
        maxVoices = 10;
        extSyns = IdentitySet.new;
        debug = false;
        nons = Dictionary.new();
        bufsDelay = Buffer.allocConsecutive(2,context.server,48000*4,1);


        bufs.put("tape",Buffer.alloc(context.server, context.server.sampleRate * 18.0, 2));
        // a take of one track alone (lib/recorder.lua, the "track" sources): up to 60 s
        bufs.put("rectrack",Buffer.alloc(context.server, context.server.sampleRate * 61.0, 2));
        // bilun's two tables. Noise, upper half of shape: a short loop of bits, the bits of a 4- to
        // 15-bit shift register one after the other (bilunOff, bilunLen: where each register's loop
        // starts in the buffer and how long it is). Data: sixteen patterns, each the low byte of a
        // small sum of a counter, which comes round every 32768 counts.
        bilunOff=Array.newClear(12);
        bilunLen=Array.newClear(12);
        bilunBits=FloatArray.new(70000);
        (4..15).do({ arg bits,i;
            var x=1,n=0,go=true;
            bilunOff[i]=bilunBits.size;
            while({ go },{
                var bit=(x bitXor: (x>>1)) bitAnd: 1;
                x=(x>>1) bitOr: (bit<<(bits-1));
                bilunBits=bilunBits.add(if((x bitAnd: 1)==1,{1.0},{-1.0}));
                n=n+1;
                go=(x!=1) and: { n<32768 };
            });
            bilunLen[i]=n;
        });
        bufs.put("bilun_bits",Buffer.loadCollection(context.server,bilunBits));
        bilunData=FloatArray.newClear(16*32768);
        16.do({ arg k;
            var q=k div: 4, kind=k%4, at=k*32768;
            32768.do({ arg c;
                var o;
                // (only the low byte is heard, and that of a product is the product of the low bytes')
                o=switch(kind,
                    0,{ (c bitAnd: 255)*(((c>>(3+q)) bitOr: (c>>5)) bitAnd: 255) },
                    1,{ ((c>>1) bitXor: ((c bitAnd: 255)*(3+k))) bitXor: (c>>(2+q)) },
                    2,{ (((c bitAnd: 255)*(5+k)) bitAnd: (c>>3)) bitOr: (((c bitAnd: 255)*3) bitAnd: (c>>(4+q))) },
                    { (c<<(1+q)) bitXor: (((c>>2) bitAnd: 255)*((c>>(5-q)) bitAnd: 255)) });
                bilunData[at+c]=((o bitAnd: 255)-128)/128*0.8;
            });
        });
        bufs.put("bilun_data",Buffer.loadCollection(context.server,bilunData));
        // a sample voice's play position (seconds) and the instrument it plays (its watch arg): the
        // sample screen draws the playhead of its own instrument only
        oscs.put("position",OSCFunc({ |msg| NetAddr("127.0.0.1", 10111).sendMsg("progress",msg[3],msg[4]); }, '/position'));
        oscs.put("audition",OSCFunc({ |msg| NetAddr("127.0.0.1", 10111).sendMsg("audition",msg[3],msg[3]); }, '/audition'));
        oscs.put("amplitude",OSCFunc({ |msg| NetAddr("127.0.0.1", 10111).sendMsg("amplitude",
                msg[3],msg[4],
                msg[5],msg[6],
                msg[7],msg[8],
                msg[9],msg[10],
                msg[11],msg[12],
                msg[13],msg[14],
                msg[15],msg[16],
                msg[17],msg[18],
                msg[19],msg[20],
                msg[21],msg[22]
        ); }, '/amplitude'));

        context.server.sync;

        // one track's bus into the take buffer (lib/recorder.lua): what its voices play, at the
        // track's volume, without its sends. mono: both channels are the two mixed. It ends by
        // itself when the buffer is full.
        SynthDef("rectrack",{
            arg bus=0,buf=0,gain=1,mono=0;
            var snd=In.ar(bus,2)*Lag.kr(gain,0.02);
            var mid=(snd[0]+snd[1])*0.5;
            snd=Select.ar(mono>0,[snd,[mid,mid]]);
            RecordBuf.ar(snd,buf,loop:0,doneAction:2);
        }).add;

        // mixer
        SynthDef("mixer",{
            arg bus1,bus2,bus3,bus4,bus5,
                bus6,bus7,bus8,bus9,bus10;
            var attackTime=0.01;
            var releaseTime=2;
            var movingAverage=5;
            var amp1=Clip.kr(Amplitude.kr(In.ar(bus1,2),attackTime,releaseTime).ampdb+24,-48,12);
            var amp2=Clip.kr(Amplitude.kr(In.ar(bus2,2),attackTime,releaseTime).ampdb+24,-48,12);
            var amp3=Clip.kr(Amplitude.kr(In.ar(bus3,2),attackTime,releaseTime).ampdb+24,-48,12);
            var amp4=Clip.kr(Amplitude.kr(In.ar(bus4,2),attackTime,releaseTime).ampdb+24,-48,12);
            var amp5=Clip.kr(Amplitude.kr(In.ar(bus5,2),attackTime,releaseTime).ampdb+24,-48,12);
            var amp6=Clip.kr(Amplitude.kr(In.ar(bus6,2),attackTime,releaseTime).ampdb+24,-48,12);
            var amp7=Clip.kr(Amplitude.kr(In.ar(bus7,2),attackTime,releaseTime).ampdb+24,-48,12);
            var amp8=Clip.kr(Amplitude.kr(In.ar(bus8,2),attackTime,releaseTime).ampdb+24,-48,12);
            var amp9=Clip.kr(Amplitude.kr(In.ar(bus9,2),attackTime,releaseTime).ampdb+24,-48,12);
            var amp10=Clip.kr(Amplitude.kr(In.ar(bus10,2),attackTime,releaseTime).ampdb+24,-48,12);
            SendReply.kr(Impulse.kr(10),"/amplitude",[
                amp1[0],amp1[1],
                amp2[0],amp2[1],
                amp3[0],amp3[1],
                amp4[0],amp4[1],
                amp5[0],amp5[1],
                amp6[0],amp6[1],
                amp7[0],amp7[1],
                amp8[0],amp8[1],
                amp9[0],amp9[1],
                amp10[0],amp10[1],
            ]);
        }).add;

        // an LFO (lib/lfo.lua): moves one arg around its centre (in the field's units), clipped to lo..hi,
        // then converts (conv 0: as is, 1: note -> Hz, 2: dB -> amplitude, 3: semitones -> ratio) and
        // multiplies by mul.
        // mode 0 free, 1 retrig (restarts on t_trig), 2 hold (one cycle from t_trig, then holds the end),
        // 3 once (one cycle from t_trig, then rests). t_reset (transport start) restarts every mode.
        // kind 0: an LFO. 1-3: an envelope (AD, AHD, ADSR) that restarts on every note and moves
        // the arg by amount (below 0: down); ADSR releases after len, the note's length.
        SynthDef("zlfo",{
            arg out=0,shape=0,pulses=96,bpm=120,amount=0.5,up=0,mode=0,
                center=0,lo=0,hi=1,conv=0,mul=1,t_trig=0,t_reset=0,
                kind=0,atk=0.01,hld=0,dec=0.3,sus=0.5,rel=0.3,len=0.25;
            var freq=bpm/60*24/pulses.max(1);
            var note=t_trig>0;
            var reset=t_reset>0;
            var restart=(reset+(note*(mode>0)))>0;
            var loop=Phasor.kr(restart,freq/ControlRate.ir,0,1,0);
            var oneshot=mode>1;
            var started=SetResetFF.kr(note*oneshot,reset);
            var sweep=Sweep.kr(restart,freq);
            var done=sweep>=1;
            var ph=Select.kr(oneshot,[loop,Select.kr(started,[1,sweep]).min(0.9999)]);
            var active=Select.kr(oneshot,[1,started*((1-done)+(done*(mode<3)))]);
            var wrapped=(ph-Delay1.kr(ph))<0;
            var rtrig=(wrapped+restart)>0;
            var r1=Latch.kr(WhiteNoise.kr,rtrig);
            var r0=Latch.kr(Delay1.kr(r1),rtrig);
            var e=exp(5)-1;
            var s=Select.kr(shape.clip(0,8),[
                sin(2pi*ph),
                1-((((ph+0.25).wrap(0,1))*4)-2).abs,
                (ph*2)-1,
                1-(ph*2),
                ((ph<0.5)*2)-1,
                r1,
                r0+((r1-r0)*(0.5-(0.5*cos(pi*ph)))),
                (((exp(5*ph)-1)/e)*2)-1,
                (((exp(5*(1-ph))-1)/e)*2)-1
            ]);
            // envelopes: a gate held for len after each note; low for the note's own control
            // block, so a note that comes while it's still high starts it again
            var gate=EnvGen.kr(Env.new([0,1,1,0],[0,len,0]),t_trig)*(1-note);
            var ahd=EnvGen.kr(Env.new([0,1,1,0],[atk,hld,dec],[0,0,-4]),gate);
            var adsr=EnvGen.kr(Env.adsr(atk,dec,sus,rel,1,[0,-4,-4]),gate);
            var m=Select.kr(kind>0,[Select.kr(up,[s,(s+1)/2])*active,Select.kr(kind>2,[ahd,adsr])]);
            var v=(center+(m*amount*(hi-lo))).clip(lo,hi);
            v=Select.kr(conv.clip(0,3),[v,v.midicps,v.dbamp,v.midiratio])*mul;
            Out.kr(out,v);
        }).add;

        // <mx.synths>
        SynthDef("synthy",{
            arg hz=220,amp=1.0,gate=1,sub=0,glide=1,bend=0,
            attack=0.01,decay=0.2,sustain=0.9,release=5,
            mod1=0,mod2=0,mod3=0,mod4=0,lpf=18000,pan=0,duration=600,lasthz=220;
            var snd,note,env,detune,stereo,lowcut,chorus,res;
            hz=Clip.kr(hz,10,18000);mod1=Lag.kr(mod1);mod2=Lag.kr(mod2);mod3=Lag.kr(mod3);mod4=Lag.kr(mod4);
            hz = XLine.kr(start: lasthz, end: hz, dur: glide + 0.001);
            note=Lag.kr(hz,0.001).cpsmidi+Lag.kr(bend,0.01);
            env=EnvGen.ar(Env.adsr(attack,decay,sustain,release),(gate-EnvGen.kr(Env.new([0,0,1],[duration,0]))),doneAction:2);
            env=env*EnvGen.ar(Env.new([1,0],[\gate_release.kr(1)]),Trig.kr(\gate_done.kr(0)),doneAction:2);
            sub=Lag.kr(sub,1);
            snd=Pan2.ar(Pulse.ar((note-12).midicps,LinLin.kr(LFTri.kr(0.5),-1,1,0.2,0.8))*sub);
            stereo=LinLin.kr(mod1,-1,1,0,1);
            lowcut=LinExp.kr(mod2,-1,1,25,11000);
            res=LinExp.kr(mod3,-1,1,0.25,1.75);
            detune=LinExp.kr(mod4,-1,1,0.00001,0.3);
            snd=snd+Mix.ar({
                arg i;
                var snd2;
                snd2=SawDPW.ar((note+(detune*(i*2-1))).midicps);
                snd2=RLPF.ar(snd2,LinExp.kr(SinOsc.kr(rrand(1/30,1/10),rrand(0,2*pi)),-1,1,lowcut,12000),res);
                snd2=DelayC.ar(snd2, rrand(0.01,0.03), LFNoise1.kr(Rand(5,10),0.01,0.02)/15);
                Pan2.ar(snd2,VarLag.kr(LFNoise0.kr(1/3),3,warp:\sine)*stereo)
            }!2);
            snd = Balance2.ar(snd[0],snd[1],Lag.kr(pan,0.1));
            snd = LPF.ar(snd,Lag.kr(lpf)) * env * amp / 8;
            snd = snd * EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2); // voice stealing: 20 ms fade
            snd = snd * Lag.kr(\vol.kr(1),0.02); // live track volume
            Out.ar(\outtrack.kr(0),snd);Out.ar(\out.kr(0),\compressible.kr(0,0.05)*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.05)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.05))*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.05)*snd);Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.05)*snd);
        }).add;

        // https://gist.github.com/audionerd/fe50790b7601cba65ddd855caffb05ad
        SynthDef("supersaw",{
            arg hz=220,amp=1.0,gate=1,sub=0,glide=1,bend=0,
            attack=0.01,decay=0.2,sustain=0.9,release=5,
            mod1=0,mod2=0,mod3=0,mod4=0,lpf=18000,pan=0,duration=600,lasthz=220;
            var detuneFactor,snd,note,mix,freq,env,detune,stereo,lowcut,chorus,res,detuneCurve,centerGain,sideGain,center,freqs,side;
            hz=Clip.kr(hz,10,18000);mod1=Lag.kr(mod1);mod2=Lag.kr(mod2);mod3=Lag.kr(mod3);mod4=Lag.kr(mod4);
            hz = XLine.kr(start: lasthz, end: hz, dur: glide + 0.001);
            note=Lag.kr(hz,0.001).cpsmidi+Lag.kr(bend,0.01);
            env=EnvGen.ar(Env.adsr(attack,decay,sustain,release),(gate-EnvGen.kr(Env.new([0,0,1],[duration,0]))),doneAction:2);
            env=env*EnvGen.ar(Env.new([1,0],[\gate_release.kr(1)]),Trig.kr(\gate_done.kr(0)),doneAction:2);
            sub=Lag.kr(sub,1);
            snd=Pan2.ar(Pulse.ar((note-12).midicps,LinLin.kr(LFTri.kr(0.5),-1,1,0.2,0.8))*sub);
            mix=LinLin.kr(mod1,-1,1,0,1);
            stereo=LinLin.kr(mod1,-1,1,0,1);
            res=LinExp.kr(mod3,-1,1,0.65,1.0);
            detune=LinLin.kr(mod4,-1,1,0,1);
            freq=note.midicps;
            detuneCurve = { |x|
                (10028.7312891634*x.pow(11)) -
                (50818.8652045924*x.pow(10)) +
                (111363.4808729368*x.pow(9)) -
                (138150.6761080548*x.pow(8)) +
                (106649.6679158292*x.pow(7)) -
                (53046.9642751875*x.pow(6)) +
                (17019.9518580080*x.pow(5)) -
                (3425.0836591318*x.pow(4)) +
                (404.2703938388*x.pow(3)) -
                (24.1878824391*x.pow(2)) +
                (0.6717417634*x) +
                0.0030115596
            };
            centerGain = { |x| (-0.55366 * x) + 0.99785 };
            sideGain = { |x| (-0.73764 * x.pow(2)) + (1.2841 * x) + 0.044372 };

            center = Pan2.ar(LFSaw.ar(freq, Rand()));
            // https://scsynth.org/t/simple-fm-synthesis-question/5483/9
            detuneFactor = freq * detuneCurve.(detune);
            freqs = [
                (freq - (detuneFactor * 0.11002313)),
                (freq - (detuneFactor * 0.06288439)),
                (freq - (detuneFactor * 0.01952356)),
                (freq + (detuneFactor * 0.01991221)),
                (freq + (detuneFactor * 0.06216538)),
                (freq + (detuneFactor * 0.10745242))
            ];
            // freqs = [
            //     (freq - (freq*(detuneCurve.(detune))*0.11002313)),
            //     (freq - (freq*(detuneCurve.(detune))*0.06288439)),
            //     (freq - (freq*(detuneCurve.(detune))*0.01952356)),
            //     (freq + (freq*(detuneCurve.(detune))*0.01991221)),
            //     (freq + (freq*(detuneCurve.(detune))*0.06216538)),
            //     (freq + (freq*(detuneCurve.(detune))*0.10745242))
            // ];
            side=Pan2.ar(LFSaw.ar(freqs[0], Rand(0, 2))+LFSaw.ar(freqs[1], Rand(0, 2))+LFSaw.ar(freqs[2], Rand(0, 2)),stereo);
            side=side+Pan2.ar(LFSaw.ar(freqs[3], Rand(0, 2))+LFSaw.ar(freqs[4], Rand(0, 2))+LFSaw.ar(freqs[5], Rand(0, 2)),stereo.neg);

            snd = (center * centerGain.(mix)) + (side * sideGain.(mix));

            snd = Balance2.ar(snd[0],snd[1],Lag.kr(pan,0.1));
            snd = RLPF.ar(snd,Lag.kr(lpf),res) * env * amp / 8;
            snd = snd * EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2); // voice stealing: 20 ms fade
            snd = snd * Lag.kr(\vol.kr(1),0.02); // live track volume
            Out.ar(\outtrack.kr(0),snd);Out.ar(\out.kr(0),\compressible.kr(0,0.05)*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.05)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.05))*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.05)*snd);Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.05)*snd);
        }).add;

        SynthDef("bigbass",{
            arg hz=220,amp=1.0,gate=1,sub=0,glide=1,bend=0,
            attack=0.01,decay=0.2,sustain=0.9,release=5,
            mod1=0,mod2=0,mod3=0,mod4=0,lpf=18000,pan=0,duration=600,lasthz=220;
            var snd,note,freq,oscfreq,env,envFilter,detune,distortion,lowcut,chorus,res;
            hz=Clip.kr(hz,10,18000);mod1=Lag.kr(mod1);mod2=Lag.kr(mod2);mod3=Lag.kr(mod3);mod4=Lag.kr(mod4);
            hz = XLine.kr(start: lasthz, end: hz, dur: glide + 0.001);
            note=Lag.kr(hz,0.001).cpsmidi+Lag.kr(bend,0.01);
            env=EnvGen.ar(Env.adsr(attack,decay,sustain,release),(gate-EnvGen.kr(Env.new([0,0,1],[duration,0]))),doneAction:2);
            env=env*EnvGen.ar(Env.new([1,0],[\gate_release.kr(1)]),Trig.kr(\gate_done.kr(0)),doneAction:2);
            sub=Lag.kr(sub,1);
            distortion=LinLin.kr(mod1,-1,1,1,20);
            lowcut=LinLin.kr(mod2,-1,1,1,16);
            res=LinLin.kr(mod3,-1,1,-4,8);
            detune=LinLin.kr(mod4,-1,1,-0.6,0.62);
            freq=note.midicps/2;

            oscfreq = {freq * LFNoise2.kr(0.5).range(1-detune, 1+detune)}!3;
            snd = Splay.ar(LFSaw.ar(oscfreq));
            envFilter = Env.adsr(attack/4, 4, 0, release).kr(gate: (gate-EnvGen.kr(Env.new([0,0,1],[duration,0]))));
            snd = (snd*distortion).tanh;
            snd=BLowShelf.ar(snd,freq,1,res);
            snd = LPF.ar(snd, (envFilter*freq*lowcut) + (2*freq));
            snd = (snd*envFilter).tanh;

            snd = Balance2.ar(snd[0],snd[1],Lag.kr(pan,0.1));
            snd = LPF.ar(snd,Lag.kr(lpf)) * env * amp / 2;
            snd = snd * EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2); // voice stealing: 20 ms fade
            snd = snd * Lag.kr(\vol.kr(1),0.02); // live track volume
            Out.ar(\outtrack.kr(0),snd);Out.ar(\out.kr(0),\compressible.kr(0,0.05)*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.05)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.05))*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.05)*snd);Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.05)*snd);
        }).add;

        SynthDef("casio",{
            arg hz=220,amp=1.0,gate=1,sub=0,glide=1,bend=0,
            attack=0.01,decay=0.2,sustain=0.9,release=5,
            mod1=0,mod2=0,mod3=0,mod4=0,lpf=18000,pan=0,duration=600,lasthz=220;
            var freq, env, freqBase, freqRes, pdbase, pd, pdres, pdi, snd,res,detuning,artifacts,phasing;
            hz=Clip.kr(hz,10,18000);mod1=Lag.kr(mod1);mod2=Lag.kr(mod2);mod3=Lag.kr(mod3);mod4=Lag.kr(mod4);
            hz = XLine.kr(start: lasthz, end: hz, dur: glide + 0.001);
            hz=(Lag.kr(hz,0.001).cpsmidi + Lag.kr(bend,0.01)).midicps; // bend after the glide, so it stays live
            env=EnvGen.ar(Env.adsr(attack,decay,sustain,release),(gate-EnvGen.kr(Env.new([0,0,1],[duration,0]))),doneAction:2);
            env=env*EnvGen.ar(Env.new([1,0],[\gate_release.kr(1)]),Trig.kr(\gate_done.kr(0)),doneAction:2);
            artifacts=LinLin.kr(mod1,-1,1,1,10);
            phasing=LinExp.kr(mod2,-1,1,0.125,8);
            res=LinExp.kr(mod3,-1,1,0.1,10);
            detuning=LinExp.kr(mod4,-1,1,0.000001,0.02);
            freq=[hz*(1-detuning),hz*(1+detuning)];
            freqBase=freq;
            freqRes=SinOsc.kr(Rand(0.01,0.2),0).range(freqBase/2,freqBase*2)*res;
            pdbase=Impulse.ar(freqBase);
            pd=Phasor.ar(pdbase,2*pi*freqBase/context.server.sampleRate*phasing,0,2pi);
            pdres=Phasor.ar(pdbase,2*pi*freqRes/context.server.sampleRate*phasing,0,2pi);
            pdi=LinLin.ar((2pi-pd).max(0),0,2pi,0,1);
            snd=Lag.ar(SinOsc.ar(0,pdres)*pdi,1/freqBase);
            snd = LPF.ar(snd,Clip.kr(hz*artifacts,20,18000));
            snd = Pan2.ar(snd,Lag.kr(pan,0.1));
            snd = LPF.ar(snd,Lag.kr(lpf)) * env * amp / 5;
            snd = snd * EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2); // voice stealing: 20 ms fade
            snd = snd * Lag.kr(\vol.kr(1),0.02); // live track volume
            Out.ar(\outtrack.kr(0),snd);Out.ar(\out.kr(0),\compressible.kr(0,0.05)*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.05)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.05))*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.05)*snd);Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.05)*snd);
        }).add;

        SynthDef("icarus",{
            arg hz=220,amp=1.0,gate=1,sub=1.0,glide=1,bend=0,
            attack=0.1,decay=0.2,sustain=0.9,release=5,
            mod1=0,mod2=0,mod3=0,mod4=0,lpf=18000,pan=0,duration=1,lasthz=220;
            var bass,basshz,feedback=0.5,delaytime=0.25, delaytimelag=0.1;
            var ender,snd,local,in,ampcheck,env,detuning=0.1,pwmcenter=0.5,pwmwidth=0.4,pwmfreq=1.5;
            hz=Clip.kr(hz,10,18000);mod1=Lag.kr(mod1);mod2=Lag.kr(mod2);mod3=Lag.kr(mod3);mod4=Lag.kr(mod4);
            hz = XLine.kr(start: lasthz, end: hz, dur: glide + 0.001);
            feedback=LinLin.kr(mod1,-1,1,0.1,2);
            delaytime=LinLin.kr(mod2,-1,1,0.05,0.6);
            pwmwidth=LinLin.kr(mod3,-1,1,0.1,0.9);
            detuning=LinExp.kr(mod4,-1,1,0.01,1);

            hz=(Lag.kr(hz,0.001).cpsmidi + Lag.kr(bend,0.01)).midicps;
            snd=Mix.new({VarSaw.ar(
                hz+(SinOsc.kr(LFNoise0.kr(1),Rand(0,3))*
                    (((hz).cpsmidi+1).midicps-(hz))*detuning),
                width:LFTri.kr(pwmfreq+rrand(0.1,0.3),mul:pwmwidth/2,add:pwmcenter),
                mul:0.25
            )}!2);
            snd=snd+Mix.new({VarSaw.ar(
                hz/2+(SinOsc.kr(LFNoise0.kr(1),Rand(0,3))*
                    (((hz/2).cpsmidi+1).midicps-(hz/2))*detuning),
                width:LFTri.kr(pwmfreq+rrand(0.1,0.3),mul:pwmwidth/2,add:pwmcenter),
                mul:0.15
            )}!2);

            basshz=hz;
            basshz=Select.kr(basshz>90,[basshz,basshz/2]);
            basshz=Select.kr(basshz>90,[basshz,basshz/2]);
            bass=PulseDPW.ar(basshz,width:SinOsc.kr(1/3).range(0.2,0.4));
            bass=bass+LPF.ar(WhiteNoise.ar(SinOsc.kr(1/rrand(3,4)).range(1,rrand(3,4))),2*basshz);
            bass = Pan2.ar(bass,LFTri.kr(1/6.12).range(-0.2,0.2));
            bass = HPF.ar(bass,20);
            bass = LPF.ar(bass,SinOsc.kr(0.1).range(2,5)*basshz);


            ampcheck = Amplitude.kr(Mix.ar(snd));
            snd = snd * (ampcheck > 0.02); // noise gate
            local = LocalIn.ar(2);
            local = OnePole.ar(local, 0.4);
            local = OnePole.ar(local, -0.08);
            local = Rotate2.ar(local[0], local[1],0.2);
            local = DelayC.ar(local, 0.5,
                Lag.kr(delaytime,0.2)
            );
            local = LeakDC.ar(local);
            local = ((local + snd) * 1.25).softclip;

            LocalOut.ar(local*Lag.kr(feedback,1));


            snd= Balance2.ar(local[0],local[1],Lag.kr(pan,0.01));
            snd=snd+(SinOsc.kr(0.123,Rand(0,3)).range(0.2,1.0)*bass*Lag.kr(sub,0.01));

            env=EnvGen.ar(Env.adsr(attack,decay,sustain,release),(gate-EnvGen.kr(Env.new([0,0,1],[duration,0]))),doneAction:2);
            env=env*EnvGen.ar(Env.new([1,0],[\gate_release.kr(1)]),Trig.kr(\gate_done.kr(0)),doneAction:2);

            snd = LPF.ar(snd,Lag.kr(lpf)) * env * amp / 8;
            snd = snd * EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2); // voice stealing: 20 ms fade
            snd = snd * Lag.kr(\vol.kr(1),0.02); // live track volume
            Out.ar(\outtrack.kr(0),snd);Out.ar(\out.kr(0),\compressible.kr(0,0.05)*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.05)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.05))*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.05)*snd);Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.05)*snd);
        }).add;

        // port of STK's Rhodey (yamaha DX7-style Fender Rhodes) https://sccode.org/1-522
        SynthDef("epiano",{
            arg hz=220,amp=1.0,gate=1,sub=0,glide=1,bend=0,
            attack=0.01,decay=0.2,sustain=0.9,release=5,
            mod1=0,mod2=0,mod3=0,mod4=0,lpf=18000,pan=0,duration=600,lasthz=220;

            // all of these range from 0 to 1
            var vel = 0.8, modIndex = 0.2, mix = 0.2, lfoSpeed = 0.4, lfoDepth = 0.1;
            var env1, env2, env3, env4;
            var osc1, osc2, osc3, osc4, snd;
            var env;
            env=EnvGen.ar(Env.adsr(attack,decay,sustain,release),(gate-EnvGen.kr(Env.new([0,0,1],[duration,0]))),doneAction:2);
            env=env*EnvGen.ar(Env.new([1,0],[\gate_release.kr(1)]),Trig.kr(\gate_done.kr(0)),doneAction:2);
            hz=Clip.kr(hz,10,18000);mod1=Lag.kr(mod1);mod2=Lag.kr(mod2);mod3=Lag.kr(mod3);mod4=Lag.kr(mod4);
            hz = XLine.kr(start: lasthz, end: hz, dur: glide + 0.001);
            hz=(Lag.kr(hz,0.001).cpsmidi + Lag.kr(bend,0.01)).midicps;
            lfoDepth=LinExp.kr(mod1,-1,1,0.01,1);
            mix=LinLin.kr(mod2,-1,1,0.0,0.4);
            modIndex=LinExp.kr(mod3,-1,1,0.01,4);
            lfoSpeed=LinLin.kr(mod4,-1,1,0,0.5);

            lfoSpeed = lfoSpeed * 12;

            hz = hz * 2;

            env1 = EnvGen.ar(Env.adsr(0.001, 1.25, 0.5, release, curve: \lin),gate);
            env2 = EnvGen.ar(Env.adsr(0.001, 1.00, 0.5, release, curve: \lin),gate);
            env3 = EnvGen.ar(Env.adsr(0.001, 1.50, 0.5, release, curve: \lin),gate);
            env4 = EnvGen.ar(Env.adsr(0.001, 1.50, 0.5, release, curve: \lin),gate);

            osc4 = SinOsc.ar(hz * 0.5) * 2pi * 2 * 0.535887 * modIndex * env4 * vel;
            osc3 = SinOsc.ar(hz, osc4) * env3 * vel;
            osc2 = SinOsc.ar(hz * 15) * 2pi * 0.05 * env2 * vel;
            osc1 = SinOsc.ar(hz, osc2) * env1 * vel;
            snd = Mix((osc3 * (1 - mix)) + (osc1 * mix));
            snd = snd * (SinOsc.ar(lfoSpeed) * lfoDepth + 1);

            snd = Pan2.ar(snd,Lag.kr(pan,0.1));

            snd = LPF.ar(snd,Lag.kr(lpf)) * env * amp / 8;
            snd = snd * EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2); // voice stealing: 20 ms fade
            snd = snd * Lag.kr(\vol.kr(1),0.02); // live track volume
            Out.ar(\outtrack.kr(0),snd);Out.ar(\out.kr(0),\compressible.kr(0,0.05)*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.05)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.05))*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.05)*snd);Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.05)*snd);
        }).add;


        SynthDef("toshiya",{
            arg hz=220,amp=1.0,gate=1,sub=0,glide=1,bend=0,
            attack=0.01,decay=0.2,sustain=0.9,release=5,
            mod1=0,mod2=0,mod3=0,mod4=0,lpf=18000,pan=0,duration=600,lasthz=220;
            var snd,note,env,detune,stereo,lowcut,chorus,klanky,klankyvol;
            hz=Clip.kr(hz,10,18000);mod1=Lag.kr(mod1);mod2=Lag.kr(mod2);mod3=Lag.kr(mod3);mod4=Lag.kr(mod4);
            hz = XLine.kr(start: lasthz, end: hz, dur: glide + 0.001);
            detune=LinExp.kr(mod1,-1,1,0.001,0.1);
            klankyvol=LinLin.kr(mod2,-1,1,0,2);
            lowcut=LinExp.kr(mod3,-1,1,25,11000);
            chorus=LinExp.kr(mod4,-1,1,0.2,5);

            note=Lag.kr(hz,0.001).cpsmidi + Lag.kr(bend,0.01);
            env=EnvGen.ar(Env.adsr(attack,decay,sustain,release),(gate-EnvGen.kr(Env.new([0,0,1],[duration,0]))),doneAction:2);
            env=env*EnvGen.ar(Env.new([1,0],[\gate_release.kr(1)]),Trig.kr(\gate_done.kr(0)),doneAction:2);
            sub=Lag.kr(sub,1);
            snd=Pan2.ar(SinOsc.ar((note-12).midicps,LinLin.kr(LFTri.kr(0.5),-1,1,0.2,0.8))/12*amp,SinOsc.kr(0.1,mul:0.2))*sub;
            snd=snd+Mix.ar({
                arg i;
                var snd2;
                snd2=SinOsc.ar((note+(detune*(i*2-1))).midicps);
                snd2=LPF.ar(snd2,LinExp.kr(SinOsc.kr(rrand(1/30,1/10),rrand(0,2*pi)),-1,1,lowcut,12000),2);
                snd2=DelayC.ar(snd2, rrand(0.01,0.03), LFNoise1.kr(Rand(5,10),0.01,0.02)/NRand(10,20,3)*chorus );
                Pan2.ar(snd2,VarLag.kr(LFNoise0.kr(1/3),3,warp:\sine))
            }!2);
            snd=snd+(Amplitude.kr(snd)*VarLag.kr(LFNoise0.kr(1),1,warp:\sine).range(0.1,1.0)*klankyvol*Klank.ar(`[[hz, hz*2+2, hz*4+5, hz*8+2], nil, [1, 1, 1, 1]], PinkNoise.ar([0.007, 0.007])));
            snd = Balance2.ar(snd[0],snd[1],Lag.kr(pan,0.1));
            snd = LPF.ar(snd,Lag.kr(lpf)) * env * amp / 8;
            snd = snd * EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2); // voice stealing: 20 ms fade
            snd = snd * Lag.kr(\vol.kr(1),0.02); // live track volume
            Out.ar(\outtrack.kr(0),snd);Out.ar(\out.kr(0),\compressible.kr(0,0.05)*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.05)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.05))*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.05)*snd);Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.05)*snd);
        }).add;

        SynthDef("malone",{
            arg hz=220,amp=1.0,gate=1,sub=0,glide=1,bend=0,
            attack=0.01,decay=0.2,sustain=0.9,release=5,
            mod1=0,mod2=0,mod3=0,mod4=0,lpf=18000,pan=0,duration=600,lasthz=220;
            var snd,note,env, basshz,bass, detuning,pw, res,filt,detuningSpeed;
            hz=Clip.kr(hz,10,18000);mod1=Lag.kr(mod1);mod2=Lag.kr(mod2);mod3=Lag.kr(mod3);mod4=Lag.kr(mod4);
            hz = XLine.kr(start: lasthz, end: hz, dur: glide + 0.001);
            detuningSpeed=LinExp.kr(mod1,-1,1,0.1,10);
            filt=LinLin.kr(mod2,-1,1,2,10);
            res=LinExp.kr(mod3,-1,1,0.25,4);
            detuning=LinExp.kr(mod4,-1,1,0.002,0.8);
            hz=(Lag.kr(hz,0.001).cpsmidi + Lag.kr(bend,0.01)).midicps;
            note=hz.cpsmidi;
            env=EnvGen.ar(Env.adsr(attack,decay,sustain,release),(gate-EnvGen.kr(Env.new([0,0,1],[duration,0]))),doneAction:2);
            env=env*EnvGen.ar(Env.new([1,0],[\gate_release.kr(1)]),Trig.kr(\gate_done.kr(0)),doneAction:2);
            snd=Mix.ar(Array.fill(1,{
                arg i;
                var hz_,snd_;
                hz_=((2*hz).cpsmidi+SinOsc.kr(detuningSpeed*Rand(0.1,0.5),Rand(0,pi)).range(detuning.neg,detuning)).midicps;
                snd_=PulseDPW.ar(hz_,0.17);
                snd_=snd_+PulseDPW.ar(hz_/2,0.17);
                snd_=snd_+PulseDPW.ar(hz_*2,0.17);
                snd_=snd_+LFTri.ar(hz_/4);
                snd_=RLPF.ar(snd_,Clip.kr(hz_*filt,hz_*1.5,16000),Clip.kr(LFTri.kr([0.5,0.45]).range(0.3,1)*res,0.2,2));
                Pan2.ar(snd_,VarLag.kr(LFNoise0.kr(1/3),3,warp:\sine))/10
            }));


            basshz=hz;
            basshz=Select.kr(basshz>90,[basshz,basshz/2]);
            basshz=Select.kr(basshz>90,[basshz,basshz/2]);
            bass=PulseDPW.ar(basshz,width:SinOsc.kr(1/3).range(0.2,0.4));
            bass=bass+LPF.ar(WhiteNoise.ar(SinOsc.kr(1/rrand(3,4)).range(1,rrand(3,4))),2*basshz);
            bass = Pan2.ar(bass,LFTri.kr(1/6.12).range(-0.2,0.2));
            bass = HPF.ar(bass,20);
            bass = LPF.ar(bass,SinOsc.kr(0.1).range(2,5)*basshz);
            snd=snd+(SinOsc.kr(0.123).range(0.2,1.0)*bass*Lag.kr(sub,0.01));

            snd = Balance2.ar(snd[0],snd[1],Lag.kr(pan,0.1));
            snd = LPF.ar(snd,Lag.kr(lpf)) * env * amp / 8;
            snd = snd * EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2); // voice stealing: 20 ms fade
            snd = snd * Lag.kr(\vol.kr(1),0.02); // live track volume
            Out.ar(\outtrack.kr(0),snd);Out.ar(\out.kr(0),\compressible.kr(0,0.05)*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.05)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.05))*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.05)*snd);Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.05)*snd);
        }).add;

        // http://sccode.org/1-51n
        SynthDef("kalimba",{
            arg hz=220,amp=1.0,gate=1,sub=0,glide=1,bend=0,
            attack=0.01,decay=0.2,sustain=0.9,release=0.8,
            mod1=0,mod2=0,mod3=0,mod4=0,lpf=18000,pan=0,duration=0.5,lasthz=220;
            var snd,env,click,mix;
            hz=Clip.kr(hz,10,18000);mod1=Lag.kr(mod1);mod2=Lag.kr(mod2);mod3=Lag.kr(mod3);mod4=Lag.kr(mod4);
            hz = XLine.kr(start: lasthz, end: hz, dur: glide + 0.001);
            hz=(Lag.kr(hz,0.001).cpsmidi + Lag.kr(bend,0.01)).midicps;
            env=EnvGen.ar(Env.adsr(attack,0,1.0,release),(gate-EnvGen.kr(Env.new([0,0,1],[duration,0]))),doneAction:2);
            env=env*EnvGen.ar(Env.new([1,0],[\gate_release.kr(1)]),Trig.kr(\gate_done.kr(0)),doneAction:2);
            mix=LinLin.kr(mod4,-1,1,0.01,0.4);

            // Basic tone is a SinOsc
            snd = SinOsc.ar((hz.cpsmidi+mod4).midicps);
            snd = HPF.ar( LPF.ar(snd, 380), 40);
            // The "clicking" sounds are modeled with a bank of resonators excited by enveloped white noise
            click = DynKlank.ar(`[
                // the resonant frequencies are randomized a little to add variation
                // there are two high resonant freqs and one quiet "bass" freq to give it some depth
                [240*ExpRand(0.97, 1.02), 2020*ExpRand(0.97, 1.02), 3151*ExpRand(0.97, 1.02)],
                [-9, 0, -5].dbamp,
                [0.8, 0.07, 0.08]
            ], BPF.ar(PinkNoise.ar, Rand(5500,8500), Rand(0.05,0.2)) * EnvGen.ar(Env.perc(0.001, 0.01)));
            snd = (snd*mix) + (click*(1-mix));
            snd = Splay.ar(snd,center:Rand(-1,1)*LinLin.kr(mod1,-1,1,0,1));

            snd=Vibrato.ar(
                snd,
                rate:LinExp.kr(mod2,-1,1,0.0001,20),
                depth:LinExp.kr(mod3,-1,1,0.0001,1)
            );

            snd = Balance2.ar(snd[0],snd[1],Lag.kr(pan,0.1));
            snd = LPF.ar(snd,Lag.kr(lpf)) * env * amp;
            snd = snd * EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2); // voice stealing: 20 ms fade
            snd = snd * Lag.kr(\vol.kr(1),0.02); // live track volume
            Out.ar(\outtrack.kr(0),snd);Out.ar(\out.kr(0),\compressible.kr(0,0.05)*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.05)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.05))*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.05)*snd);Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.05)*snd);
        }).add;

        SynthDef("mdapiano",{
            arg hz=220,amp=1.0,gate=1,sub=0,glide=1,
            attack=0.01,decay=0.2,sustain=0.9,release=5,
            mod1=0,mod2=0,mod3=0,mod4=0,lpf=18000,pan=0,duration=600,lasthz=220;
            var snd,env,tuning;
            hz=Clip.kr(hz,10,18000);mod1=Lag.kr(mod1);mod2=Lag.kr(mod2);mod3=Lag.kr(mod3);mod4=Lag.kr(mod4);
            hz = XLine.kr(start: lasthz, end: hz, dur: glide + 0.001);
            hz=Lag.kr(hz,0.001);
            env=EnvGen.ar(Env.adsr(attack,0,1.0,release),(gate-EnvGen.kr(Env.new([0,0,1],[duration,0]))),doneAction:2);
            env=env*EnvGen.ar(Env.new([1,0],[\gate_release.kr(1)]),Trig.kr(\gate_done.kr(0)),doneAction:2);

            tuning=LinLin.kr(Clip.kr(mod4),0,1,0,1);
            snd=MdaPiano.ar(
                freq:hz,
                gate:gate,
                decay:decay,
                release:release,
                stereo:LinLin.kr(mod1,-1,1,0.3,1),
                vel:Rand(40,80),
                tune:Rand(0.5+tuning.neg,0.5+tuning)
            );
            snd=Vibrato.ar(
                snd,
                rate:LinExp.kr(mod2,-1,1,0.0001,20),
                depth:LinExp.kr(mod3,-1,1,0.0001,1)
            );
            snd = Pan2.ar(snd,Lag.kr(pan,0.1));
            snd = LPF.ar(snd,Lag.kr(lpf)) * env * amp / 6;
            snd = snd * EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2); // voice stealing: 20 ms fade
            snd = snd * Lag.kr(\vol.kr(1),0.02); // live track volume
            Out.ar(\outtrack.kr(0),snd);Out.ar(\out.kr(0),\compressible.kr(0,0.05)*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.05)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.05))*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.05)*snd);Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.05)*snd);
        }).add;

        // https://github.com/monome/dust/blob/master/lib/sc/Engine_PolyPerc.sc
        SynthDef("polyperc",{
            arg hz=220,amp=1.0,gate=1,sub=0,glide=1,bend=0,
            attack=0.01,decay=0.2,sustain=0.9,release=5,
            mod1=0,mod2=0,mod3=0,mod4=0,lpf=18000,pan=0,duration=600,lasthz=220;
            var snd,filt,env,pw,co,gain,detune,note;
            hz=Clip.kr(hz,10,18000);mod1=Lag.kr(mod1);mod2=Lag.kr(mod2);mod3=Lag.kr(mod3);mod4=Lag.kr(mod4);
            hz = XLine.kr(start: lasthz, end: hz, dur: glide + 0.001);
            hz=Lag.kr(hz,0.001);
            pw=LinLin.kr(mod1,-1,1,0.3,0.7);
            co=LinExp.kr(mod2,-1,1,hz,Clip.kr(10*hz,200,18000));
            gain=LinLin.kr(mod3,-1,1,0.25,3);
            detune=LinExp.kr(mod4,-1,1,0.00001,0.3);
            note=Lag.kr(hz.cpsmidi,glide) + Lag.kr(bend,0.01); // bend outside the glide lag
            snd = Pulse.ar([note-detune,note+detune].midicps, pw);
            snd = MoogFF.ar(snd,co,gain);
            env=EnvGen.ar(Env.adsr(attack,decay,sustain,release),(gate-EnvGen.kr(Env.new([0,0,1],[duration,0]))),doneAction:2);
            env=env*EnvGen.ar(Env.new([1,0],[\gate_release.kr(1)]),Trig.kr(\gate_done.kr(0)),doneAction:2);
            snd = Balance2.ar(snd[0],snd[1],Lag.kr(pan,0.1));
            snd = LPF.ar(snd,Lag.kr(lpf)) * env * amp / 2;
            snd = snd * EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2); // voice stealing: 20 ms fade
            snd = snd * Lag.kr(\vol.kr(1),0.02); // live track volume
            Out.ar(\outtrack.kr(0),snd);Out.ar(\out.kr(0),\compressible.kr(0,0.05)*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.05)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.05))*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.05)*snd);Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.05)*snd);
        }).add;

        // https://github.com/catfact/zebra/blob/master/lib/Engine_DreadMoon.sc#L20-L41
        SynthDef("dreadpiano",{
            arg hz=220,amp=1.0,pan=0,gate=1,
            sub=0,glide=1,bend=0,
            attack=0.01,decay=0.2,sustain=0.9,release=5,
            mod1=0,mod2=0,mod3=0,mod4=0,lpf=18000,duration=600,lasthz=220;
            var snd,note,env, damp;
            var noise, string, delaytime,  noise_env, damp_mul;
            var noise_hz = 4000, noise_attack=0.002, noise_decay=0.06,
            tune_up = 1.0005, tune_down = 0.9996, string_decay=3.0,
            lpf_ratio=2.0, lpf_rq = 4.0, hpf_hz = 40, damp_time=0.1;
            hz=Clip.kr(hz,10,18000);mod1=Lag.kr(mod1);mod2=Lag.kr(mod2);mod3=Lag.kr(mod3);mod4=Lag.kr(mod4);
            hz = XLine.kr(start: lasthz, end: hz, dur: glide + 0.001);
            // mods
            string_decay=LinLin.kr(mod1,-1,1,0.1,6);
            noise_hz=LinExp.kr(mod2,-1,1,200,16000);
            lpf_rq=LinLin.kr(mod3,-1,1,0.1,8);
            tune_up=1+LinLin.kr(mod4,-1,1,0.0001,0.0005*4);
            tune_down=1-LinLin.kr(mod4,-1,1,0.00005,0.0004*4);

            hz=(Lag.kr(hz,0.001).cpsmidi + Lag.kr(bend,0.01)).midicps;
            env=EnvGen.ar(Env.adsr(attack,decay,sustain,release),(gate-EnvGen.kr(Env.new([0,0,1],[duration,0]))),doneAction:2);
            env=env*EnvGen.ar(Env.new([1,0],[\gate_release.kr(1)]),Trig.kr(\gate_done.kr(0)),doneAction:2);

            damp = 0;
            damp_mul = LagUD.ar(K2A.ar(1.0 - damp), 0, damp_time);

            noise_env = Decay2.ar(Impulse.ar(0));
            noise = LFNoise2.ar(noise_hz) * noise_env;

            delaytime = 1.0 / (hz * [tune_up, tune_down]);
            string = Mix.new(CombL.ar(noise, delaytime, delaytime, string_decay * damp_mul));

            snd = RLPF.ar(string, lpf_ratio * hz, lpf_rq);
            snd = HPF.ar(snd, hpf_hz);
            snd = Pan2.ar(snd,Lag.kr(pan,0.1));

            snd = LPF.ar(snd,Lag.kr(lpf)) * env * amp / 5;
            snd = snd * EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2); // voice stealing: 20 ms fade
            snd = snd * Lag.kr(\vol.kr(1),0.02); // live track volume
            Out.ar(\outtrack.kr(0),snd);Out.ar(\out.kr(0),\compressible.kr(0,0.05)*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.05)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.05))*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.05)*snd);Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.05)*snd);
        }).add;

        SynthDef("aaaaaa",{
            arg hz=220,amp=1.0,pan=0,gate=1,
            sub=0,glide=1,bend=0,
            attack=0.01,decay=0.2,sustain=0.9,release=5,
            mod1=0,mod2=0,mod3=0,mod4=0,lpf=18000,duration=600,lasthz=220;
            var saw, wiggle, snd;
            // frequencies drawn from https://slideplayer.com/slide/15020921/
            var f1a = [290, 420, 580, 720, 690, 550, 400, 280];
            var f2a = [750, 1000, 790, 1100, 1600, 1750, 1900, 2200];
            var f3a = [2300, 2350, 2400, 2500, 2600, 2700, 2800, 3300];
            var f4a = [3500, 3500, 3500, 3500, 3500, 3500, 3500, 3500];
            var f1b = [390, 435, 590, 850, 860, 600, 420, 360];
            var f2b = [900, 1100, 850, 1200, 2200, 2350, 2500, 2750];
            var f3b = [2850, 2900, 3000, 3000, 3100, 3200, 3300, 3800];
            var f4b = [4000, 4000, 4000, 4000, 4000, 4000, 4000, 4000];
            var f1c = [420, 590, 640, 1100, 1000, 700, 575, 375];
            var f2c = [1200, 1300, 1100, 1300, 2500, 2700, 2800, 3200];
            var f3c = [3200, 3250, 3300, 3400, 3500, 3600, 3700, 4200];
            var f4c = [4500, 4500, 4500, 4500, 4500, 4500, 4500, 4500];
            var f1, f2, f3, f4;
            var a1, a2, a3, a4;
            var q1, q2, q3, q4;
            var voice, vowel, tilt, cons, detune, focus, div, reso;
            var env;
            hz=Clip.kr(hz,10,18000);mod1=Lag.kr(mod1);mod2=Lag.kr(mod2);mod3=Lag.kr(mod3);mod4=Lag.kr(mod4);
            hz = XLine.kr(start: lasthz, end: hz, dur: glide + 0.001);
            voice=Select.kr( (mod1 > -0.99), [hz.explin(100, 1000, 0, 2), LinLin.kr(mod1, -1, 1, 0, 2)]);
            vowel=LinLin.kr(mod2, -1, 1, 0, 7);
            tilt=LinLin.kr(mod2, -1, 1, 0.3, 0.6) * LinLin.kr(mod4, -1, 1, 0.6, 1.1);
            reso = LinLin.kr(mod4, -1, 1, 0.1, 0.23);
            detune = LinLin.kr(mod3, -1, 1, 0, 0.015);
            focus = -1 * LinLin.kr(mod3, -1, 1, 0, 1);
            div = LinLin.kr(mod3, -1, 1, 1, 7).sqrt;
            cons = mod4.linlin(-1, 1, -0.5, 0.8);

            f1 = LinSelectX.kr(voice, LinSelectX.kr(vowel, [f1a, f1b, f1c].flop));
            f2 = LinSelectX.kr(voice, LinSelectX.kr(vowel, [f2a, f2b, f2c].flop));
            f3 = LinSelectX.kr(voice, LinSelectX.kr(vowel, [f3a, f3b, f3c].flop));
            f4 = LinSelectX.kr(voice, LinSelectX.kr(vowel, [f4a, f4b, f4c].flop));
            a1 = 1;
            a2 = tilt;
            a3 = tilt ** 1.5;
            a4 = tilt ** 2;
            q1 = reso;
            q2 = q1/1.5;
            q3 = q2/1.5;
            q4 = reso/10;

                hz=(Lag.kr(hz,0.001).cpsmidi + Lag.kr(bend,0.01)).midicps;
            saw = VarSaw.ar(hz*(1+ (detune * [-1, 0.7, -0.3, 0, 0.3, -0.7, 1])), width: 0).collect({ |item, index|
            Pan2.ar(item, index.linlin(0, 6, -1, 1)*SinOsc.kr(Rand.new(0.1, 0.3))*focus)
            });
            wiggle = EnvGen.kr(Env.perc(attackTime: 0.0, releaseTime: 0.15), doneAction: Done.none);
            snd = HPF.ar(
                Mix.new(BBandPass.ar(saw, ([
                f1,
                f2 * (1 + (cons*wiggle)),
                f3,
                f4]!2).flop,
                ([q1, q2, q3, q4]!2).flop) * ([a1, a2, a3, a4]!2).flop),
            20);

            env=EnvGen.ar(Env.adsr(attack,decay,sustain,release),(gate-EnvGen.kr(Env.new([0,0,1],[duration,0]))),doneAction:2);
            env=env*EnvGen.ar(Env.new([1,0],[\gate_release.kr(1)]),Trig.kr(\gate_done.kr(0)),doneAction:2);

            snd = Balance2.ar(snd[0], snd[1], Lag.kr(pan,0.1)).tanh;

            snd = LPF.ar(snd,Lag.kr(lpf)) * env * amp / 5;
            snd = snd * EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2); // voice stealing: 20 ms fade
            snd = snd * Lag.kr(\vol.kr(1),0.02); // live track volume
            Out.ar(\outtrack.kr(0),snd);Out.ar(\out.kr(0),\compressible.kr(0,0.05)*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.05)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.05))*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.05)*snd);Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.05)*snd);
        }).add;

        SynthDef("triangles",{
            arg hz=220,amp=1.0,gate=1,sub=0,glide=1,bend=0,
            attack=0.01,decay=0.2,sustain=0.9,release=5,
            mod1=0,mod2=0,mod3=0,mod4=0,lpf=18000,pan=0,duration=600,lasthz=220;
            var snd,env,bellow_env,bellow,
            detune_cents,detune_semitones,
            f_cents,freq_a,freq_b,decimation_bits,decimation_rate,
            noise_level,vibrato_rate,vibrato_depth;
            hz=Clip.kr(hz,10,18000);mod1=Lag.kr(mod1);mod2=Lag.kr(mod2);mod3=Lag.kr(mod3);mod4=Lag.kr(mod4);
            //hz=XLine.kr(start: lasthz, end: hz, dur: glide + 0.001);
            hz=Lag.kr(hz,0.001);
            hz=(hz.cpsmidi+Lag.kr(bend,0.01)).midicps;
            env=EnvGen.ar(Env.adsr(attack,decay,sustain,release),(gate-EnvGen.kr(Env.new([0,0,1],[duration,0]))),doneAction:2);
            env=env*EnvGen.ar(Env.new([1,0],[\gate_release.kr(1)]),Trig.kr(\gate_done.kr(0)),doneAction:2);

            bellow=LinLin.kr(mod1,-1,1,0,1);
            decimation_bits = LinLin.kr(mod2, -1, 1, 24, 4);
            decimation_rate = LinLin.kr(mod2, -1, 1, 44100, 8000);
            noise_level = LinLin.kr(mod2, -1, 1, 0, 0.5);
            detune_semitones = LinLin.kr(mod3, -1, 1, -24, 24);
            vibrato_rate = LinLin.kr(mod4, -1, 1, 0, 5);
            vibrato_depth = LinExp.kr(mod4, -1, 1, 0.001, 0.3);

            bellow_env = EnvGen.kr(Env.step([bellow, 1-bellow], [attack, release], 1), gate: gate);
            freq_a = hz;
            freq_b = (hz.cpsmidi + detune_semitones.round).midicps;

            snd = Mix.new([
                SelectX.ar(bellow_env.lag, [
                    DPW3Tri.ar(Vibrato.ar(freq_a, vibrato_rate, vibrato_depth)),
                    DPW3Tri.ar(Vibrato.ar(freq_b, vibrato_rate, vibrato_depth)),
                ]),
                PinkNoise.ar(noise_level),
            ]);
            snd = Decimator.ar(snd, decimation_rate, decimation_bits);

            snd = Pan2.ar(snd,Lag.kr(pan,0.1));
            snd = LPF.ar(snd,Lag.kr(lpf)) * env * amp / 8;
            snd = snd * EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2); // voice stealing: 20 ms fade
            snd = snd * Lag.kr(\vol.kr(1),0.02); // live track volume
            Out.ar(\outtrack.kr(0),snd);Out.ar(\out.kr(0),\compressible.kr(0,0.05)*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.05)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.05))*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.05)*snd);Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.05)*snd);
        }).add;

        // </mx.synths>

        //passersby/zassersby
        //split the two different envelope modes into two different synthdefs because
        //1. easier to trigger and kill each note via the voice allocation method of zyxdrasil
        //2. it saves some cpu power by not defining and running 3 filters at a time. Instead its 1 filter for lpg and 2 for ASR
        SynthDef("passersby_asr",{

           arg gate=1, duration=600, hz = 220, lasthz = 220, pitchBendRatio = 1, glide = 0, fm1Ratio = 0.66, fm2Ratio = 3.3, fm1Amount = 0.0, fm2Amount = 0.0,
            waveFolds = 0, attack = 0.04, peak = 10000, release=5, amp = 1, pan=0,
            auxEnvAmt=0,auxEnvRel=40,auxEnvFold=0,auxEnvfm1=0,auxEnvfm2=0,auxEnvhz=0;
            
            var snd, controlLag = 0.01,
            modFreq, mod1, mod2, mod1Index, mod2Index, mod1Freq, mod2Freq, sinOsc,
            filterEnvLow, asrEnvelope, asrFilterFreq, asrSignal, auxEnvelope;


            // Lag inputs
            hz = XLine.kr(start: lasthz, end: hz, dur: glide + 0.001);
            hz = Lag.kr(hz, 0.007 + glide) * Lag.kr(pitchBendRatio, 0.01); // bend (live, LFO) after the glide
            fm1Ratio = Lag.kr(fm1Ratio, controlLag);
            fm2Ratio = Lag.kr(fm2Ratio, controlLag);
            fm1Amount = Lag.kr(fm1Amount.squared, controlLag);
            fm2Amount = Lag.kr(fm2Amount.squared, controlLag);

            waveFolds = Lag.kr(waveFolds, controlLag);
            peak = Lag.kr(peak, controlLag);
            auxEnvAmt = Lag.kr(auxEnvAmt, controlLag);
            auxEnvFold = Lag.kr(auxEnvFold, controlLag);
            auxEnvfm1 = Lag.kr(auxEnvfm1, controlLag);
            auxEnvfm2 = Lag.kr(auxEnvfm2, controlLag);
            auxEnvhz = Lag.kr(auxEnvhz, controlLag);

            //routable auxiliary envelope :)
            auxEnvelope = EnvGen.ar(envelope: Env.new(levels: [0, 1, 0], times: [0.003, auxEnvRel], curve: [4, -20]), gate: (gate-EnvGen.kr(Env.new([0,0,1],[duration,0]))));
            waveFolds = Clip.kr((waveFolds+(auxEnvelope*3*auxEnvAmt*auxEnvFold)),0,3);
            fm1Amount = Clip.kr((fm1Amount+(auxEnvelope*auxEnvAmt*auxEnvfm1)),0,1);
            fm2Amount = Clip.kr((fm2Amount+(auxEnvelope*auxEnvAmt*auxEnvfm2)),0,1);
            hz = hz + (auxEnvelope*auxEnvAmt*2500*auxEnvhz);

             // Modulators
            mod1Index = fm1Amount * 22;
            mod1Freq = hz * fm1Ratio * LFNoise2.kr(freq: 0.1, mul: 0.001, add: 1);
            mod1 = SinOsc.ar(freq: mod1Freq, phase: 0, mul: mod1Index * mod1Freq, add: 0);
            mod2Index = fm2Amount * 12;
            mod2Freq = hz * fm2Ratio * LFNoise2.kr(freq: 0.1, mul: 0.005, add: 1);
            mod2 = SinOsc.ar(freq: mod2Freq, phase: 0, mul: mod2Index * mod2Freq, add: 0);
            modFreq = hz + mod1 + mod2; 

            // Sine and triangle
            sinOsc = SinOsc.ar(freq: modFreq, phase: 0, mul: 0.5);

            
			// Fold
			snd = Fold.ar(in: sinOsc * (1 + (waveFolds * 2)), lo: -0.5, hi: 0.5);

			// Hack away some aliasing
			snd = LPF.ar(in: snd, freq: 12000);

			// Noise
			snd = snd + PinkNoise.ar(mul: 0.003);

			// LPG
            filterEnvLow = peak.min(300);

            asrEnvelope = EnvGen.ar(envelope: Env.asr(attackTime: attack, sustainLevel: 1, releaseTime: release, curve: -4), gate: (gate-EnvGen.kr(Env.new([0,0,1],[duration,0]))),doneAction:2);
            asrFilterFreq = asrEnvelope.linlin(0, 1, filterEnvLow, peak);

            asrSignal = RLPF.ar(in: snd, freq: asrFilterFreq, rq: 0.95);
            asrSignal = RLPF.ar(in: asrSignal, freq: asrFilterFreq, rq: 0.95);

            asrSignal = asrSignal * asrEnvelope; 

            
			snd = asrSignal;
            snd = snd*EnvGen.ar(Env.new([1,0],[\gate_release.kr(1)]),Trig.kr(\gate_done.kr(0)),doneAction:2);
            snd = snd*amp/2;
            snd = Pan2.ar(snd,Lag.kr(pan,0.1));

                                    snd = snd * EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2); // voice stealing: 20 ms fade
                                    snd = snd * Lag.kr(\vol.kr(1),0.02)*levelMakeup[\zassersby].dbamp; // live track volume
			Out.ar(\outtrack.kr(0),snd);
            Out.ar(\out.kr(0),\compressible.kr(0,0.05)*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.05)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.05))*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.05)*snd);
            Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);
            Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.05)*snd);  
        }).add;

        SynthDef("passersby_lpg",{

            arg gate=1, duration=600, hz = 220, lasthz = 220, pitchBendRatio = 1, glide = 0, fm1Ratio = 0.66, fm2Ratio = 3.3, fm1Amount = 0.0, fm2Amount = 0.0,
            waveFolds = 0, attack = 0.04, peak = 10000, release=5, amp = 1, pan=0,
            auxEnvAmt=0,auxEnvRel=40,auxEnvFold=0,auxEnvfm1=0,auxEnvfm2=0,auxEnvhz=0;
            
            var snd, controlLag = 0.01,
            modFreq, mod1, mod2, mod1Index, mod2Index, mod1Freq, mod2Freq, sinOsc,
            filterEnvLow, lpgEnvelope, lpgEnvelope2, lpgSignal, auxEnvelope;


            // Lag inputs
            hz = XLine.kr(start: lasthz, end: hz, dur: glide + 0.001);
            hz = Lag.kr(hz, 0.007 + glide) * Lag.kr(pitchBendRatio, 0.01); // bend (live, LFO) after the glide
            fm1Ratio = Lag.kr(fm1Ratio, controlLag);
            fm2Ratio = Lag.kr(fm2Ratio, controlLag);
            fm1Amount = Lag.kr(fm1Amount.squared, controlLag);
            fm2Amount = Lag.kr(fm2Amount.squared, controlLag);

            waveFolds = Lag.kr(waveFolds, controlLag);
            peak = Lag.kr(peak, controlLag);
            auxEnvAmt = Lag.kr(auxEnvAmt, controlLag);
            auxEnvFold = Lag.kr(auxEnvFold, controlLag);
            auxEnvfm1 = Lag.kr(auxEnvfm1, controlLag);
            auxEnvfm2 = Lag.kr(auxEnvfm2, controlLag);
            auxEnvhz = Lag.kr(auxEnvhz, controlLag);

            //routable auxiliary envelope :)
            auxEnvelope = EnvGen.ar(envelope: Env.new(levels: [0, 1, 0], times: [0.003, auxEnvRel], curve: [4, -20]), gate: (gate-EnvGen.kr(Env.new([0,0,1],[duration,0]))));
            waveFolds = Clip.kr((waveFolds+(auxEnvelope*3*auxEnvAmt*auxEnvFold)),0,3);
            fm1Amount = Clip.kr((fm1Amount+(auxEnvelope*auxEnvAmt*auxEnvfm1)),0,1);
            fm2Amount = Clip.kr((fm2Amount+(auxEnvelope*auxEnvAmt*auxEnvfm2)),0,1);
            hz = hz + (auxEnvelope*auxEnvAmt*2500*auxEnvhz);

             // Modulators
            mod1Index = fm1Amount * 22;
            mod1Freq = hz * fm1Ratio * LFNoise2.kr(freq: 0.1, mul: 0.001, add: 1);
            mod1 = SinOsc.ar(freq: mod1Freq, phase: 0, mul: mod1Index * mod1Freq, add: 0);
            mod2Index = fm2Amount * 12;
            mod2Freq = hz * fm2Ratio * LFNoise2.kr(freq: 0.1, mul: 0.005, add: 1);
            mod2 = SinOsc.ar(freq: mod2Freq, phase: 0, mul: mod2Index * mod2Freq, add: 0);
            modFreq = hz + mod1 + mod2; 
        
            // Sine and triangle
            sinOsc = SinOsc.ar(freq: modFreq, phase: 0, mul: 0.5);
            
			// Fold
			snd = Fold.ar(in: sinOsc * (1 + (waveFolds * 2)), lo: -0.5, hi: 0.5);

			// Hack away some aliasing
			snd = LPF.ar(in: snd, freq: 12000);

			// Noise
			snd = snd + PinkNoise.ar(mul: 0.003);

			// LPG
            filterEnvLow = peak.min(300);

            lpgEnvelope= EnvGen.ar(envelope: Env.new(levels: [0, 1, 0], times: [0.003, release], curve: [4, -20]), gate: (gate-EnvGen.kr(Env.new([0,0,1],[duration,0]))),doneAction:2);
            lpgEnvelope2=EnvGen.ar(envelope: Env.new(levels: [0, 1, 0], times: [0.002, release], curve: [4, -10]), gate: (gate-EnvGen.kr(Env.new([0,0,1],[duration,0]))),doneAction:2);

            lpgSignal = RLPF.ar(in: snd, freq: lpgEnvelope.linlin(0, 1, filterEnvLow, peak), rq: 0.9);
            lpgSignal = lpgSignal * lpgEnvelope2;  
            

			snd = lpgSignal;
            snd = snd*EnvGen.ar(Env.new([1,0],[\gate_release.kr(1)]),Trig.kr(\gate_done.kr(0)),doneAction:2);
            snd = snd*amp/2;
            snd = Pan2.ar(snd,Lag.kr(pan,0.1));

                                    snd = snd * EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2); // voice stealing: 20 ms fade
                                    snd = snd * Lag.kr(\vol.kr(1),0.02)*levelMakeup[\zassersby].dbamp; // live track volume
			Out.ar(\outtrack.kr(0),snd);
            Out.ar(\out.kr(0),\compressible.kr(0,0.05)*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.05)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.05))*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.05)*snd);
            Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);
            Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.05)*snd);  
        }).add;
        //passersby ends

        // einradda: saw, pulse, sub and noise into a 4-pole ladder filter (MoogFF), one ADSR for the
        // filter and the amp. cutoff is a note: the envelope (up to +96 semitones) and key follow
        // (from C4) add semitones to it. Near res 1 it whistles at the cutoff (self-oscillation); make-up
        // gain and a limiter keep the level in line. bend is in semitones, after the glide.
        SynthDef("einradda",{
            arg hz=220,lasthz=220,glide=0,bend=0,amp=1,gate=1,duration=600,
                saw=1,pulse=0,pw=0.5,sub=0.5,subtype=0,noise=0,
                cutoff=50,res=0.3,envamt=0.5,keyfollow=0.5,drive=0,
                attack=0.005,decay=0.3,sustain=0.4,release=0.1,pan=0;
            var freq,env,snd,cut,r;
            freq=XLine.kr(lasthz,hz,glide+0.001)*Lag.kr(bend,0.01).midiratio;
            // open for duration seconds; open from the first sample, or Done fires at once and frees the voice
            env=EnvGen.kr(Env.adsr(attack,decay,sustain,release),gate*(Sweep.kr<duration));
            FreeSelf.kr(TDelay.kr(Done.kr(env),0.03)); // after the limiter's lookahead (freed at once: a click)
            snd=(Saw.ar(freq)*Lag.kr(saw,0.01))
                +(Pulse.ar(freq,Lag.kr(pw,0.01).clip(0.05,0.5))*Lag.kr(pulse,0.01))
                +(Select.ar(subtype.clip(0,2),[Pulse.ar(freq*0.5,0.5),Pulse.ar(freq*0.25,0.5),Pulse.ar(freq*0.25,0.25)])*Lag.kr(sub,0.01))
                +(WhiteNoise.ar*Lag.kr(noise,0.01)*0.5);
            snd=LeakDC.ar(snd*0.5);
            snd=SelectX.ar(Lag.kr(drive,0.01),[snd,(snd*6).tanh*0.6]);
            cut=(Lag.kr(cutoff,0.01)+(env*Lag.kr(envamt,0.01)*96)+((freq.cpsmidi-60)*Lag.kr(keyfollow,0.01))).clip(12,130).midicps.min(18000);
            r=Lag.kr(res,0.01);
            snd=MoogFF.ar(snd,cut,r*3.95)*(1+r);
            // MoogFF hardly rings by itself: near full resonance a sine at the cutoff takes over
            snd=snd+(SinOsc.ar(cut)*((r-0.85).max(0)/0.15)*0.3);
            snd=Limiter.ar(snd*env*amp,0.5,0.005);
            snd=snd*EnvGen.ar(Env.new([1,0],[\gate_release.kr(0.1)]),Trig.kr(\gate_done.kr(0)),doneAction:2);
            snd=Pan2.ar(snd,Lag.kr(pan,0.01));
            snd=snd*EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2); // voice stealing: 20 ms fade
            snd=snd*Lag.kr(\vol.kr(1),0.02)*levelMakeup[\einradda].dbamp; // live track volume
            Out.ar(\outtrack.kr(0),snd);
            Out.ar(\out.kr(0),\compressible.kr(0,0.01)*(1-\sendreverb.kr(0,0.01))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.01)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.01))*(1-\sendreverb.kr(0,0.01))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.01)*snd);
            Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);
            Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.01)*snd);
        }).add;


        // synk: a mono synth of sixteen oscillator models after the simple ones of Mutable Instruments
        // Braids (as Zyxi's fletta plays them), written here with stock UGens: the character of each,
        // not its samples. "synk1" to "synk16", in the order of the instrument's model row
        // (lib/instrument_schema.lua synk_model). Each model takes the pitch, timbre and color (0-1);
        // then a 4-pole ladder low-pass (cutoff a note), one ADSR for the amp, glide and bend, as einradda.
        // the intervals of the "3 ..." models, in semitones: 65 stops along timbre and color (Braids' table)
        synkIntervals=[-24,-24,-24+(4/128),-23,-22,-21,-20,-19,-18,-17-(4/128),-17,-16,-15,-14,-13,
            -12-(4/128),-12,-11,-10,-9,-8,-7-(4/128),-7,-6,-5,-4,-3,-2,-1,
            -24/128,-8/128,-4/128,0,4/128,8/128,24/128,
            1,2,3,4,5,6,7,7+(4/128),8,9,10,11,12,12+(4/128),13,14,15,16,17,17+(4/128),
            18,19,20,21,22,23,24-(4/128),24,24];
        synkInterval={ arg p;
            var x=p.clip(0,1)*63.99;
            var i=x.floor;
            var a=Select.kr(i,synkIntervals);
            var b=Select.kr((i+1).min(64),synkIntervals);
            Lag.kr(a+((b-a)*(x-i)),0.02).midiratio
        };
        // what rounds a step off, for a phase p (0-1) that moves dp a sample (polyBLEP)
        synkBlep={ arg p,dp;
            var t1=p/dp;
            var t2=(p-1)/dp;
            ((p<dp)*((t1+t1)-(t1*t1)-1))+((p>(1-dp))*((t2*t2)+(t2+t2)+1))
        };
        // a saw with a second, smaller step "t" of half a cycle later: from a saw to a hollow pulse
        synkVarSaw={ arg f,t;
            var saw=Saw.ar(f);
            (saw+DelayC.ar(saw,0.05,((t*0.5)/f).min(0.05)))*(0.5+(t*0.25))
        };
        // two oscillators, the second starting again with each cycle of the first (hard sync) and tuned
        // up to 64 semitones above it (t); c is the balance of the two. Both from one phase, so they
        // stay in step; the steps are rounded off, also the one the restart makes
        synkSync={ arg f,t,c,saw;
            var dm=(f/SampleRate.ir).min(0.25);
            var r=(t*64).midiratio.min(0.45/dm).max(1);
            var ds=dm*r;
            var m=Phasor.ar(0,dm,0,1);
            var s=(m*r).frac;
            var fr=r-(r.ceil-1); // where in its cycle the second one is when it is started again (0-1]
            var edge=((m<dm)+(m>(1-dm))).min(1);
            var bm=synkBlep.(m,dm);
            var bs=synkBlep.(s,ds);
            var master,slave;
            if (saw,{
                master=((m*2)-1)-bm;
                slave=((s*2)-1)-((1-edge)*bs)-(edge*fr*bm);
            },{
                master=(((m<0.5)*2)-1)+bm-synkBlep.((m+0.5).frac,dm);
                slave=(((s<0.5)*2)-1)+((1-edge)*(bs-synkBlep.((s+0.5).frac,ds)))+(edge*(fr>=0.5)*bm);
            });
            ((master*(1-c))+(slave*c))*0.75
        };
        // three oscillators: timbre and color are the intervals of the second and the third
        synkTriple={ arg f,t,c,osc;
            var f2=(f*synkInterval.(t)).min(16000);
            var f3=(f*synkInterval.(c)).min(16000);
            (osc.(f)+osc.(f2)+osc.(f3))*0.33
        };
        // an oscillator and a square under it: color below the middle two octaves down, above it one;
        // the further from the middle, the more of it
        synkSub={ arg main,f,c;
            var g=((c-0.5).abs*2);
            var sub=(Pulse.ar(f*0.25,0.5)*(c<0.5))+(Pulse.ar(f*0.5,0.5)*(c>=0.5));
            (main*(1-g))+(sub*g)
        };
        // the modulator of the fm models: an octave above the note at color's middle, up to 32
        // semitones under or over that
        synkFmHz={ arg f,c;
            (f*(12+((c-0.5)*64)).midiratio).clip(1,16000)
        };
        synkModels=[
            // 1 saw square: timbre shapes both, color goes from the saw to the square
            { arg f,t,c; ((synkVarSaw.(f,t)*(1-c))+(Pulse.ar(f,0.5-(t*0.45))*0.58*c))*1.5 },
            // 2 fold: a sine (color 0) or a triangle (1) folded over, more with timbre; less up high
            { arg f,t,c;
                var g=1+(t*7*(1-((f.cpsmidi-80)/40)).clip(0.1,1));
                ((SinOsc.ar(f)*g*0.5pi).sin*(1-c))+((LFTri.ar(f)*g).fold2(1)*c) },
            // 3 buzz: all harmonics at one level, as many as timbre says; color detunes a second one
            { arg f,t,c;
                var n=((t*t*60)+1).min(16000/f).max(1);
                (Blip.ar(f,n)+Blip.ar(f*c.midiratio,n))*0.6 },
            // 4 square sub: timbre is the pulse width
            { arg f,t,c; synkSub.(Pulse.ar(f,0.5-(t*0.45)),f,c) },
            // 5 saw sub: timbre shapes the saw
            { arg f,t,c; synkSub.(synkVarSaw.(f,t),f,c) },
            // 6 square sync, 7 saw sync
            { arg f,t,c; synkSync.(f,t,c,false) },
            { arg f,t,c; synkSync.(f,t,c,true)*1.2 },
            // 8-11 three saws, squares, triangles, sines
            { arg f,t,c; synkTriple.(f,t,c,{ arg x; Saw.ar(x) }) },
            { arg f,t,c; synkTriple.(f,t,c,{ arg x; Pulse.ar(x,0.5) }) },
            { arg f,t,c; synkTriple.(f,t,c,{ arg x; LFTri.ar(x) })*1.4 },
            { arg f,t,c; synkTriple.(f,t,c,{ arg x; SinOsc.ar(x) })*1.4 },
            // 12 three sines ring modulated, then overdriven a little
            { arg f,t,c;
                var f2=(f*synkInterval.(t)).min(16000);
                var f3=(f*synkInterval.(c)).min(16000);
                (SinOsc.ar(f)*SinOsc.ar(f2)*SinOsc.ar(f3)*3).tanh },
            // 13 swarm: seven saws, timbre spreads them apart, color takes the lows out
            { arg f,t,c;
                var d=t*t*1.5;
                var snd=Mix.ar([-3.1,-1.9,-1.03,0,0.97,2.05,2.9].collect({ arg k; Saw.ar((f*(k*d/3).midiratio).min(16000)) }))*0.3;
                HPF.ar(snd,(f*0.25*(2**(c*5))).clip(20,8000)) },
            // 14 fm: two sines, timbre how much the one bends the other, color the interval between them
            { arg f,t,c; SinOsc.ar(f,(SinOsc.ar(synkFmHz.(f,c))*t*7).wrap2(8pi)) },
            // 15 feedback fm: the modulator bends itself too
            { arg f,t,c; SinOsc.ar(f,(SinOscFB.ar(synkFmHz.(f,c),t*1.3)*t*6).wrap2(8pi)) },
            // 16 chaotic fm: far more feedback: past the middle it breaks up into noise
            { arg f,t,c; SinOsc.ar(f,(SinOscFB.ar(synkFmHz.(f,c),t*3.2)*(1+(t*5))).wrap2(8pi)) },
        ];
        synkModels.do({ arg model,i;
        SynthDef("synk"++(i+1),{
            arg hz=220,lasthz=220,glide=0,bend=0,amp=1,gate=1,duration=600,
                timbre=0.5,color=0.5,cutoff=135,res=0,
                attack=0.005,decay=0.3,sustain=0.7,release=0.1,pan=0;
            var freq=XLine.kr(lasthz,hz,glide+0.001)*Lag.kr(bend,0.01).midiratio;
            // open for duration seconds; open from the first sample, or Done fires at once and frees the voice
            var env=EnvGen.kr(Env.adsr(attack,decay,sustain,release),gate*(Sweep.kr<duration));
            var cut=Lag.kr(cutoff,0.01).clip(12,130).midicps.min(18000);
            var r=Lag.kr(res,0.01);
            var snd;
            FreeSelf.kr(TDelay.kr(Done.kr(env),0.03)); // after the limiter's lookahead (freed at once: a click)
            snd=model.(freq,Lag.kr(timbre,0.02).clip(0,1),Lag.kr(color,0.02).clip(0,1));
            snd=LeakDC.ar(snd*0.5);
            snd=MoogFF.ar(snd,cut,r*3.95)*(1+r);
            // MoogFF hardly rings by itself: near full resonance a sine at the cutoff takes over
            snd=snd+(SinOsc.ar(cut)*((r-0.85).max(0)/0.15)*0.3);
            snd=Limiter.ar(snd*env*amp,0.5,0.005);
            snd=snd*EnvGen.ar(Env.new([1,0],[\gate_release.kr(0.1)]),Trig.kr(\gate_done.kr(0)),doneAction:2);
            snd=Pan2.ar(snd,Lag.kr(pan,0.01));
            snd=snd*EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2); // voice stealing: 20 ms fade
            snd=snd*Lag.kr(\vol.kr(1),0.02)*synkMakeup[i].dbamp; // live track volume
            Out.ar(\outtrack.kr(0),snd);
            Out.ar(\out.kr(0),\compressible.kr(0,0.01)*(1-\sendreverb.kr(0,0.01))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.01)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.01))*(1-\sendreverb.kr(0,0.01))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.01)*snd);
            Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);
            Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.01)*snd);
        }).add;
        });

        // thrir: a TB-303-style mono bass (lib/track.lua play_fn[TYPE_THRIR]). A saw or square into a
        // 4-pole ladder filter (MoogFF). The filter envelope starts with the note and decays over decay;
        // env mod sets how far it opens (up to +60 semitones over cutoff, a note). Like the 303, the
        // volume holds while the gate is open (a slide chain stays loud) and fades out over 12 ms when
        // it closes. accent (0/1, the note's) by acclevel (the instrument's, live): louder, the filter
        // opens further and decays faster. keyfollow (0-1): the cutoff moves with the note, along a
        // slide too, by that much of how far the note is from c3 (48).
        // The voice is freed 30 ms after its envelope ends, so the limiter's lookahead plays out
        // (freed at once, its last few ms were cut off: a click).
        // The gate stays open for "duration" seconds after the last
        // t_hold: a slide (thrir_note_on) sets a new hz, which glides there over slidetime, and t_hold
        // keeps the gate open for the new note's duration, so neither envelope starts again.
        SynthDef("thrir",{
            arg hz=110,slidetime=0.06,amp=1,wave=0,cutoff=48,res=0.6,envmod=0.5,decay=0.3,accent=0,
                acclevel=0.5,drive=0,duration=1,pan=0,gate=1,keyfollow=0;
            var freq,open,env,fenv,acc,dec,snd,cut,r;
            freq=Lag.kr(hz,slidetime);
            open=gate*(Sweep.kr(\t_hold.tr(0))<duration);
            acc=Lag.kr(accent*acclevel,0.005);
            dec=decay*(1-(acc*0.5));
            env=EnvGen.ar(Env.asr(0.003,1,0.012),open);
            FreeSelf.kr(TDelay.kr(Done.kr(env),0.03));
            fenv=EnvGen.kr(Env.perc(0.002,dec,1,-4));
            snd=Select.ar(wave.round.clip(0,1),[Saw.ar(freq),Pulse.ar(freq,0.5)])*0.5;
            cut=(Lag.kr(cutoff,0.01)+(fenv*((Lag.kr(envmod,0.01)*60)+(acc*24)))+((freq.cpsmidi-48)*Lag.kr(keyfollow,0.01))).clip(12,130).midicps.min(18000);
            r=Lag.kr(res,0.01);
            snd=MoogFF.ar(snd,cut,r*3.9)*(1+(r*1.5));
            snd=SelectX.ar(Lag.kr(drive,0.01),[snd,(snd*8).tanh*0.5]);
            snd=LeakDC.ar(snd);
            snd=Limiter.ar(snd*env*amp*(1+(acc*0.8)),0.5,0.005);
            snd=snd*EnvGen.ar(Env.new([1,0],[\gate_release.kr(0.012)]),Trig.kr(\gate_done.kr(0)),doneAction:2);
            snd=Pan2.ar(snd,Lag.kr(pan,0.01));
            snd=snd*EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2); // voice stealing: 20 ms fade
            snd=snd*Lag.kr(\vol.kr(1),0.02)*levelMakeup[\thrir].dbamp; // live track volume
            Out.ar(\outtrack.kr(0),snd);
            Out.ar(\out.kr(0),\compressible.kr(0,0.01)*(1-\sendreverb.kr(0,0.01))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.01)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.01))*(1-\sendreverb.kr(0,0.01))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.01)*snd);
            Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);
            Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.01)*snd);
        }).add;


        // trom: one channel of a Syncussion-style drum (after the Michigan Synth Works SY0.5). Two
        // triangle oscillators (the second at a fixed ratio of 2.76), noise, a 2-pole lowpass that
        // follows the note and starts "width" above it, and a decay-only envelope.
        // mode 0-5 = A-F: A one oscillator; B osc 2 modulates the frequency of osc 1 (metallic);
        // C both mixed; D both mixed, dropping in pitch by how hard the note is (vel), not by the
        // sweep; E B plus noise; F noise only.
        // sweep: semitones from the struck pitch to the final pitch, reached in sweepspeed seconds;
        // sweepdir 0 down, 1 up. lfo: lfodepth semitones at lfospeed Hz, lfoshape 0 triangle, 1 square.
        // sh 1: a random pitch (+-12 semitones) on each hit, stepping at lfospeed. bend: semitones.
        SynthDef("trom",{
            arg hz=110,amp=1,vel=0.75,bend=0,mode=0,width=0.5,sweep=12,sweepdir=0,sweepspeed=0.25,
                decay=0.4,lfodepth=0,lfospeed=6,lfoshape=0,sh=0,pan=0;
            var m,isD,st,freq,o1,o2,fm,noise,snd,env,fenv,cut;
            m=mode.round.clip(0,5);
            isD=(m>2.5)*(m<3.5); // mode D: velocity sets the pitch drop, the sweep is off
            // the pitch, in semitones on top of the note
            st=Lag.kr(bend,0.01)
                +(Select.kr(sweepdir.clip(0,1),[-1,1])*Lag.kr(sweep,0.01)*EnvGen.kr(Env([0,1],[sweepspeed],-4))*(1-isD))
                +(Select.kr(lfoshape.clip(0,1),[LFTri.kr(Lag.kr(lfospeed,0.01)),LFPulse.kr(Lag.kr(lfospeed,0.01))*2-1])*Lag.kr(lfodepth,0.01))
                +(Latch.kr(WhiteNoise.kr,Impulse.kr(Lag.kr(lfospeed,0.01)))*12*sh)
                +(isD*vel*12*EnvGen.kr(Env([1,0],[decay*0.5],-4)));
            freq=(hz*st.midiratio).clip(5,20000);
            o1=LFTri.ar(freq);
            o2=LFTri.ar(freq*2.76);
            fm=LFTri.ar(freq*(1+(o2*1.5)));
            noise=WhiteNoise.ar;
            snd=Select.ar(m,[o1,fm,(o1+o2)*0.6,(o1+o2)*0.6,(fm*0.6)+(noise*0.8),noise*1.8]);
            // the filter follows the note (not the sweep) and starts up to 7 octaves above it
            fenv=EnvGen.kr(Env.perc(0.001,decay,1,-4));
            cut=(hz*Lag.kr(bend,0.01).midiratio*2.5*(2**(Lag.kr(width,0.01)*7*fenv))).clip(20,18000);
            snd=RLPF.ar(snd,cut,0.8);
            env=EnvGen.ar(Env.perc(0.001,decay,1,-4),doneAction:2);
            snd=snd*env*amp*0.5;
            snd=snd*EnvGen.ar(Env.new([1,0],[\gate_release.kr(0.01)]),Trig.kr(\gate_done.kr(0)),doneAction:2);
            snd=Pan2.ar(snd,Lag.kr(pan,0.01));
            snd=snd*EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2); // voice stealing: 20 ms fade
            snd=snd*Lag.kr(\vol.kr(1),0.02)*levelMakeup[\trom].dbamp; // live track volume
            Out.ar(\outtrack.kr(0),snd);
            Out.ar(\out.kr(0),\compressible.kr(0,0.01)*(1-\sendreverb.kr(0,0.01))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.01)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.01))*(1-\sendreverb.kr(0,0.01))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.01)*snd);
            Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);
            Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.01)*snd);
        }).add;


        SynthDef("oilcan",{
            arg lpf=18000, duration= 10, freq = 91, atk = 0, fb = 5, sweep_time = 1, sweep_ix = 0.05, mod_ratio = 1.1, 
            mod_rel = 70, mod_ix = 0.01, car_rel = 0.3, fold = 0, gain = 1, routing = 0, gate = 1,pan=0;
            var headroom = 0.7, car_env, mod_env, sweep_env, pitch, mod, car, snd;

            car_env = EnvGen.ar(Env.perc(atk,car_rel), doneAction: 2, gate: (gate-EnvGen.kr(Env.new([0,0,1],[duration,0]))));
            mod_env = EnvGen.ar(Env.perc(atk,(car_rel*(mod_rel/100))), gate: (gate-EnvGen.kr(Env.new([0,0,1],[duration,0]))));
            sweep_env = EnvGen.ar(Env.perc(atk,(car_rel*(sweep_time/100))), gate: (gate-EnvGen.kr(Env.new([0,0,1],[duration,0])))) * sweep_ix;

            pitch = Clip.ar(freq + (sweep_env*5000),0,10000);

            mod = Fold.ar(SinOscFB.ar(pitch * mod_ratio, fb) * (fold+1), -1, 1) * mod_env * mod_ix;
            car = Fold.ar(SinOsc.ar(pitch + (mod*10000*(1-routing))) * (fold+1), -1, 1) * car_env;

            snd = car + (mod*routing);
            snd = snd*EnvGen.ar(Env.new([1,0],[\gate_release.kr(1)]),Trig.kr(\gate_done.kr(0)),doneAction:2); //this is added so that we can do some sick retriggering!

            snd = Clip.ar(snd, 0-headroom,headroom);
            snd = (snd * gain * Lag.kr(\vol.kr(1),0.02)).tanh; // live track volume, before the saturation as before

            snd = SelectX.ar(\decimate.kr(0).lag(0.01), [snd, Latch.ar(snd, Impulse.ar(LFNoise2.kr(0.3).exprange(1000,16e3)))]);

            snd = LPF.ar(snd,Lag.kr(lpf));

            snd = Pan2.ar(snd,Lag.kr(pan,0.1));
            snd = snd * EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2); // voice stealing: 20 ms fade
            Out.ar(\outtrack.kr(0),snd); // the Mixer screen's meter
            Out.ar(\out.kr(0),\compressible.kr(0,0.05)*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.05)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.05))*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.05)*snd);
            Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);
            Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.05)*snd); 
        }).add;


        // the record page's metronome (lib/recorder.lua): a short blip straight to the output, past
        // the mixer and the FX; accent (the bar's first beat) higher
        SynthDef("metroClick",{ arg amp=0.25, accent=0;
            var env=EnvGen.ar(Env.perc(0.001,0.05),doneAction:2);
            var snd=SinOsc.ar(Select.kr(accent>0,[1000,1600]))*env*amp;
            Out.ar(0,[snd,snd]);
        }).add;

        (1..2).do({arg ch;
        SynthDef("playerOneShot"++ch,{
            arg bufnum, id=0.0,amp=0.25, rate=1.0,sampleStart=0.0,sampleEnd=1.0, watch=0.0, xfade=0.01,t_free=0,attack=0.005,release=1000000;

            // vars
            var snd,pos,sampleDuration,sampleInit;
            var duration=BufDur.ir(bufnum);
            var frames=BufFrames.ir(bufnum);

            sampleStart=sampleStart-(xfade/2);
            sampleInit=Select.kr(sampleStart<0,[sampleStart,sampleStart+sampleEnd]);
            sampleStart=Select.kr(sampleStart<0,[sampleStart,0]);
            sampleEnd=sampleEnd+(xfade/2);
            sampleEnd=Select.kr(sampleEnd>duration,[sampleEnd,duration]);
            sampleDuration=(sampleEnd-sampleStart)/rate.abs;

            pos=Phasor.ar(
                trig:Impulse.kr(0),
                rate:rate/context.server.sampleRate,
                start:((sampleStart*(rate>0))+(sampleEnd*(rate<0))),
                end:((sampleEnd*(rate>0))+(sampleStart*(rate<0))),
                resetPos:sampleInit
            );

            snd=BufRd.ar(ch,bufnum,pos/duration*frames,
                loop:1,
                interpolation:4
            );
            snd=Pan2.ar(snd,0);

            snd=snd*amp*EnvGen.ar(Env.new([0,1,1,0],[xfade/2,sampleDuration-xfade,xfade/2]),doneAction:2);
            snd=snd*EnvGen.ar(Env.new([1,0],[xfade/2+0.001]),gate:t_free,doneAction:2);
            // envelopes
            // snd=snd*EnvGen.ar(Env.perc(attack,release),doneAction:2);

            SendReply.kr(Impulse.kr(15),'/audition',[A2K.kr(pos)]);

            Out.ar(0,snd);
        }).add;
        });


        SynthDef("defAudioIn",{
            arg ch=0,lpf=20000,lpfqr=0.707,hpf=20,hpfqr=0.909,pan=0,amp=1.0;
            var snd;
            snd=SoundIn.ar(ch);
            snd=Pan2.ar(snd,pan,amp);
            // snd=RHPF.ar(snd,hpf,hpfqr);
            // snd=RLPF.ar(snd,lpf,lpfqr);
            Out.ar(\out.kr(0),\compressible.kr(0)*(1-\sendreverb.kr(0))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0))*(1-\sendreverb.kr(0))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0)*snd);Out.ar(\outflanger.kr(0),\sendflanger.kr(0)*snd);Out.ar(\outdelay.kr(0),\senddelay.kr(0)*snd);
        }).add;

        // a MIDI instrument's external input (audio: in L, in R, in L+R): the synth it plays comes
        // back in on the norns inputs and through the track like any voice: filter, drive, pan,
        // volume, mute, sends, sidechain, the track's meter. Runs while the instrument is loaded.
        (1..2).do({arg n;
        SynthDef("extIn"++n,{
            arg ch=0, pan=0, filter=0, drive=0, gate=1, mute=0;
            var snd, snd2;
            snd=if(n==1,{ SoundIn.ar(ch) },{ SoundIn.ar([0,1]) });
            pan=Lag.kr(pan,0.05);filter=Lag.kr(filter,0.05);drive=Lag.kr(drive,0.05);
            // drive, as on the sample players
            snd2 = (snd * 30.dbamp).tanh * -10.dbamp;
            snd2 = BHiShelf.ar(BLowShelf.ar(snd2, 500, 1, -10), 3000, 1, -10);
            snd2 = (snd2 * 10.dbamp).tanh * -10.dbamp;
            snd2 = BHiShelf.ar(BLowShelf.ar(snd2, 500, 1, 10), 3000, 1, 10);
            snd2 = snd2 * -10.dbamp;
            snd = SelectX.ar(drive,[snd,snd2]);
            // DJ filter (lib/instrument_schema.lua djfilter): filter -1..1, 0 off, below 0 low-pass, above
            // high-pass, no resonance; a linear crossfade from the dry sound over the first 5%
            snd = snd + ((BLowPass.ar(snd,filter.neg.clip(0,1).linexp(0,1,20000,20),1.41)-snd)*(filter.neg*20).clip(0,1));
            snd = snd + ((BHiPass.ar(snd,filter.clip(0,1).linexp(0,1,20,20000),1.41)-snd)*(filter*20).clip(0,1));
            snd = if(n==1,{ Pan2.ar(snd,pan) },{ Balance2.ar(snd[0],snd[1],pan) });
            snd = snd * Env.asr(0.02, 1, 0.05).ar(Done.freeSelf, gate);
            snd = snd * (1-Lag.kr(mute,0.02));
            snd = snd * EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2);
            snd = snd * Lag.kr(\vol.kr(1),0.02); // live track volume
            Out.ar(\outtrack.kr(0),snd);Out.ar(\out.kr(0),\compressible.kr(0,0.05)*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.05)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.05))*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.05)*snd);Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.05)*snd);
        }).add;
        });


        (1..2).do({arg ch;
        SynthDef("playerInOut"++ch,{
            arg buf, id=0,amp=1.0, pan=0, filter=0, rate=1.0,pitch=0,sampleStart=0.0,sampleEnd=1.0,sampleIn=0.0,sampleOut=1.0, watch=0, gate=1, xfade=0.1,
            duration=10000,attack=0.001,decay=0.3,sustain=1.0,release=2.0,drive=0;

            // vars
            var snd,snd2,pos,trigger,sampleDuration,sampleDurationInOut,imp,aOrB,posA,sndA,posB,sndB,trigA,trigB;
            var durationBuffer=BufDur.ir(buf);
            var frames=BufFrames.ir(buf);
            pan=Lag.kr(pan,0.05);filter=Lag.kr(filter,0.05);drive=Lag.kr(drive,0.05); // live values glide

            rate = BufRateScale.ir(buf)*rate*pitch.midiratio;
            sampleDuration=(sampleEnd-sampleStart)/rate.abs;
            sampleDurationInOut=(sampleOut-sampleIn)/rate.abs;

            trigger=DelayN.kr(Impulse.kr(0)+Impulse.kr(1/sampleDurationInOut),sampleDuration*0.9,sampleDuration*0.9);
            aOrB=ToggleFF.kr(trigger);

            posA=Phasor.ar(
                trig:1-aOrB,
                rate:rate,
                start:sampleStart/durationBuffer*frames,
                end:sampleEnd/durationBuffer*frames,
                resetPos:sampleIn/durationBuffer*frames
            );
            sndA=BufRd.ar(ch,buf,posA,
                loop:1,
                interpolation:4
            );
            posB=Phasor.ar(
                trig:aOrB,
                rate:rate.neg,
                start:sampleStart/durationBuffer*frames,
                end:sampleEnd/durationBuffer*frames,
                resetPos:sampleOut/durationBuffer*frames
            );
            sndB=BufRd.ar(ch,buf,posB,
                loop:1,
                interpolation:4
            );

            pos=Select.kr(aOrB,[posA,posB]);
            snd=SelectX.ar(Lag.kr(aOrB,xfade),[sndA,sndB],0)*amp;

            // drive
            snd2 = (snd * 30.dbamp).tanh * -10.dbamp;
            snd2 = BHiShelf.ar(BLowShelf.ar(snd2, 500, 1, -10), 3000, 1, -10);
            snd2 = (snd2 * 10.dbamp).tanh * -10.dbamp;
            snd2 = BHiShelf.ar(BLowShelf.ar(snd2, 500, 1, 10), 3000, 1, 10);
            snd2 = snd2 * -10.dbamp;
            snd = SelectX.ar(drive,[snd,snd2]);

            // DJ filter (as extIn)
            snd = snd + ((BLowPass.ar(snd,filter.neg.clip(0,1).linexp(0,1,20000,20),1.41)-snd)*(filter.neg*20).clip(0,1));
            snd = snd + ((BHiPass.ar(snd,filter.clip(0,1).linexp(0,1,20,20000),1.41)-snd)*(filter*20).clip(0,1));
            snd = snd * Env.asr(attack, 1, release).ar(Done.freeSelf, gate * ToggleFF.kr(1-TDelay.kr(DC.kr(1),duration)) );
            snd = snd * EnvGen.ar(Env.new([1,0],[\gate_release.kr(1)]),Trig.kr(\gate_done.kr(0)),doneAction:2);
            snd=Pan2.ar(snd,0.0);
            snd=Pan2.ar(snd[0],1.neg+(2*pan))+Pan2.ar(snd[1],1+(2*pan));
            snd=Balance2.ar(snd[0],snd[1],pan);

            SendReply.kr(Impulse.kr(10)*(watch>0),'/position',[pos / BufFrames.ir(buf) * BufDur.ir(buf),watch]);

            snd = snd * EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2); // voice stealing: 20 ms fade
            snd = snd * Lag.kr(\vol.kr(1),0.02); // live track volume
            Out.ar(\outtrack.kr(0),snd/10);Out.ar(\out.kr(0),\compressible.kr(0,0.05)*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.05)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.05))*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.05)*snd);Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.05)*snd);
        }).add;
        });


        // melodic's two other modes (instrument "mode": wavetable, granular). The args, the drive, the DJ
        // filter, the envelope and the outs are playerInOut's.
        [1,2].do({ arg ch;
        var melodicTail={ arg snd,pos,buf,pan,filter,drive,attack,release,gate,duration,watch;
            var snd2;
            pan=Lag.kr(pan,0.05);filter=Lag.kr(filter,0.05);drive=Lag.kr(drive,0.05); // live values glide
            snd2 = (snd * 30.dbamp).tanh * -10.dbamp;
            snd2 = BHiShelf.ar(BLowShelf.ar(snd2, 500, 1, -10), 3000, 1, -10);
            snd2 = (snd2 * 10.dbamp).tanh * -10.dbamp;
            snd2 = BHiShelf.ar(BLowShelf.ar(snd2, 500, 1, 10), 3000, 1, 10);
            snd2 = snd2 * -10.dbamp;
            snd = SelectX.ar(drive,[snd,snd2]);
            snd = snd + ((BLowPass.ar(snd,filter.neg.clip(0,1).linexp(0,1,20000,20),1.41)-snd)*(filter.neg*20).clip(0,1));
            snd = snd + ((BHiPass.ar(snd,filter.clip(0,1).linexp(0,1,20,20000),1.41)-snd)*(filter*20).clip(0,1));
            snd = snd * Env.asr(attack, 1, release).ar(Done.freeSelf, gate * ToggleFF.kr(1-TDelay.kr(DC.kr(1),duration)) );
            snd = snd * EnvGen.ar(Env.new([1,0],[\gate_release.kr(1)]),Trig.kr(\gate_done.kr(0)),doneAction:2);
            if (ch==1,{ snd=[snd,snd]; },{ snd=snd.asArray; });
            snd=Balance2.ar(snd[0],snd[1],pan)*0.7071; // a mono file at the centre: half on each side, as playerInOut

            SendReply.kr(Impulse.kr(10)*(watch>0),'/position',[pos / BufFrames.ir(buf) * BufDur.ir(buf),watch]);

            snd = snd * EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2); // voice stealing: 20 ms fade
            snd = snd * Lag.kr(\vol.kr(1),0.02); // live track volume
            Out.ar(\outtrack.kr(0),snd/10);Out.ar(\out.kr(0),\compressible.kr(0,0.05)*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.05)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.05))*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.05)*snd);Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.05)*snd);
        };

        // wavetable: the file is a row of single cycles, each cyc frames long. position (0-1) picks the
        // cycle, and between two cycles their mix sounds. pitch 0 (the source note) is C4.
        SynthDef("wavetable"++ch,{
            arg buf, amp=1.0, pan=0, filter=0, pitch=0, position=0, cyc=2048, watch=0, gate=1,
            duration=10000,attack=0.001,release=2.0,drive=0;
            var frames=BufFrames.ir(buf);
            var n=(frames/cyc).floor.max(1);
            var p=Lag.kr(position.clip(0,1),0.05)*(n-1);
            var i=p.floor;
            var f=p-i;
            var ph=Phasor.ar(0,(60+pitch).midicps*cyc/SampleRate.ir,0,cyc);
            var a=BufRd.ar(ch,buf,ph+(i*cyc),1,4);
            var b=BufRd.ar(ch,buf,ph+((i+1).min(n-1)*cyc),1,4);
            var snd=(a+((b-a)*f))*amp;
            melodicTail.(snd,(p+0.5)*cyc,buf,pan,filter,drive,attack,release,gate,duration,watch);
        }).add;

        // granular: grains of the file under a Hann window, density a second, around position (0-1 between
        // the start and end markers); spray scatters them (1: over the whole stretch), pspread is how many
        // semitones a grain may be off. Four grains at most: where size x density is above 4, a grain
        // starts when one ends.
        SynthDef("granular"++ch,{
            arg buf, amp=1.0, pan=0, filter=0, pitch=0, position=0, sampleStart=0.0, sampleEnd=1.0,
            grainsize=0.08, density=20, spray=0, pspread=0, watch=0, gate=1,
            duration=10000,attack=0.001,release=2.0,drive=0;
            var frames=BufFrames.ir(buf);
            var startF=sampleStart/BufDur.ir(buf)*frames;
            var endF=sampleEnd/BufDur.ir(buf)*frames;
            var region=(endF-startF).max(1);
            var size=grainsize.clip(0.005,1);
            var dens=density.clip(0.5,200).min(4/size);
            var t=Impulse.ar(dens);
            var centre=startF+(Lag.kr(position.clip(0,1),0.05)*region);
            var rate=BufRateScale.ir(buf)*pitch.midiratio;
            var snd=Mix.fill(4,{ arg k;
                var tk=PulseDivider.ar(t,4,3-k);
                var pos=(Latch.ar(K2A.ar(centre),tk)+(TRand.ar(-1,1,tk)*spray.clip(0,1)*region*0.5)).clip(startF,endF-1);
                var r=rate*(TRand.ar(-1,1,tk)*pspread).midiratio;
                BufRd.ar(ch,buf,pos+Sweep.ar(tk,r*SampleRate.ir),1,4)*EnvGen.ar(Env.new([0,1,0],[0.5,0.5],\sin),tk,timeScale:size);
            });
            snd=snd*amp/(size*dens).max(1).sqrt; // grains over each other do not pile up
            melodicTail.(snd,centre,buf,pan,filter,drive,attack,release,gate,duration,watch);
        }).add;
        });

        // what a percussion voice ends with (bilun, annad, hringir): a hit of the same key cuts it
        // (gate_done, over gate_release), a stolen voice fades, then the track's volume and the outs
        percOut={ arg snd;
            snd=snd*EnvGen.ar(Env.new([1,0],[\gate_release.kr(0.01)]),Trig.kr(\gate_done.kr(0)),doneAction:2);
            snd=snd*EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2); // voice stealing: 20 ms fade
            snd=snd*Lag.kr(\vol.kr(1),0.02); // live track volume
            Out.ar(\outtrack.kr(0),snd);
            Out.ar(\out.kr(0),\compressible.kr(0,0.01)*(1-\sendreverb.kr(0,0.01))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.01)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.01))*(1-\sendreverb.kr(0,0.01))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.01)*snd);
            Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);
            Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.01)*snd);
        };

        // bilun (from Zyxi, core/bilun.cpp): short digital percussion in which nothing is smoothed. A hit
        // is "repeat" grains, "space" apart, each "length" long; a grain starts and stops dead, and every
        // phase starts again with it. shape, sweep and crush are read as it sounds. One synth for each
        // mode: 1 click (a pulse into a resonance), 2 beep (a sine), 3 noise (stepped, the note its
        // clock), 4 data (a pattern of bits), 5 zap (a sine that falls), 6 buzz (pulses that slow down
        // or speed up). The fault is rolled before the hit (bilun_note_on).
        6.do({ arg mi;
        SynthDef("bilun"++(mi+1),{
            arg hz=1000,amp=1,pan=0,length=0.03,space=0.03,repeat=1,shape=0.3,sweep=0,crush=0,bitsbuf=0,databuf=0;
            var sr=SampleRate.ir;
            var t=Sweep.ar(DC.ar(0),1);
            var rep=repeat.round.clip(1,16);
            var g=(t/space).floor.min(rep-1);
            var tg=t-(g*space); // seconds into the grain
            var on=tg<length;
            var x=(tg/length).clip(0,1);
            var gtrig=Changed.ar(g)+Impulse.ar(0); // a grain starts
            var sh=shape.clip(0,1),sw=sweep.clip(-1,1),cr=crush.clip(0,1);
            var f=(hz*(2**(sw*3*x))).clip(1,min(20000,sr*0.45));
            var snd,hold,levels;
            snd=switch(mi,
            0,{ // click: shape 0 the bare pulse, up: it rings
                var in=tg<(3/48000);
                var r=exp(-1/((0.0004+(sh*sh*length*0.6))*sr));
                var o=TwoPole.ar(in,f,r);
                Select.ar(K2A.ar(sh<0.02),[((o*(2pi*f/sr).sin*0.7*(48000/sr))+(in*(1-sh)*0.5)).tanh,in]);
            },
            1,{ // beep: a sine that starts and stops dead; shape: it fades instead, then folds over
                var s=(Phasor.ar(gtrig,f/sr,0,1)*2pi).sin;
                s=Select.ar(K2A.ar(sh>0.5),[s,(s*(1+((sh-0.5)*8))*0.5pi).sin]);
                s*(1-((sh*2).min(1)*x));
            },
            2,{ // noise: stepped, the note its clock; shape: fewer levels, then a short loop of bits
                var tick=Impulse.ar(f*16);
                var lv=2+((1-(sh*2)).max(0)*30).floor;
                var stepped=Latch.ar((((WhiteNoise.ar*0.5)+0.5)*lv).floor.min(lv-1)/(lv-1)*2-1,tick);
                var which=(11-(((sh-0.5).max(0)*2*11.99).floor)).clip(0,11);
                var n=PulseCount.ar(tick,gtrig);
                var loop=BufRd.ar(1,bitsbuf,Select.kr(which,bilunOff)+((n-1).max(0)%Select.kr(which,bilunLen)),0,1)*(n>0);
                Select.ar(K2A.ar(sh>=0.5),[stepped,loop])*0.8;
            },
            3,{ // data: a counter at 8 times the note through a small sum; shape picks which of sixteen
                var c=Phasor.ar(gtrig,f*8/sr,0,8000000).floor;
                BufRd.ar(1,databuf,((sh*16).floor.min(15)*32768)+(c%32768),0,1);
            },
            4,{ // zap: a sine that comes down fast; shape: how far it falls
                var inc=(f*(2**((1.5+(sh*6.5))*exp(tg.neg/((length*0.12)+0.0005))))/sr).min(0.45);
                (Phasor.ar(gtrig,inc,0,1)*2pi).sin*exp(x* -2.5);
            },
            { // buzz: pulses that slow down (shape below the middle) or speed up (above)
                var ph=Phasor.ar(gtrig,hz/8*(2**((sh-0.5)*10*x))/sr,0,1);
                var since=Sweep.ar((ph<Delay1.ar(ph))+gtrig,1); // seconds since the last pulse
                var w=max(2/48000,1/(f*6).max(1)); // the pulse's width follows the sweep
                (since<w)-((since>=w)*(since<(2*w))*0.6);
            });
            // crush: held for a few samples, on fewer levels
            hold=1+(cr*cr*40*sr/48000).floor;
            levels=2**(15-(13.5*cr));
            snd=Select.ar(K2A.ar(cr>0),[snd,Latch.ar((snd*levels).round/levels,Impulse.ar(sr/hold))]);
            snd=snd*on*0.9*amp;
            Line.kr(0,1,((rep-1)*space)+length+0.01,doneAction:2);
            percOut.(Pan2.ar(snd,Lag.kr(pan,0.01))*levelMakeup[\bilun].dbamp);
        }).add;
        });

        // annad (from Zyxi, core/synth.cpp Engine::annad): a six-oscillator drum.
        // one oscillator's wave at ph (0-1): morph 0 sine, 1/3 triangle, 2/3 saw, 1 square, and between.
        // The saw's and the square's steps are made smooth over a sample each side (polyBLEP).
        annadWave={ arg ph,inc,morph;
            var x=morph*3;
            var blep={ arg p,i;
                var a=p/i,b=(p-1)/i;
                ((p<i)*(a+a-(a*a)-1))+((p>(1-i))*((b*b)+b+b+1));
            };
            var half=(ph+0.5).wrap(0,1);
            var tri=1-(4*((ph+0.25).wrap(0,1)-0.5).abs);
            var saw=((2*half)-1)-blep.(half,inc);
            var square=(((ph<0.5)*2)-1)+blep.(ph,inc)-blep.(half,inc);
            ((ph*2pi).sin*(1-x).clip(0,1))+(tri*(1-(x-1).abs).clip(0,1))+(saw*(1-(x-2).abs).clip(0,1))+(square*0.8*(x-2).clip(0,1));
        };
        // annad0: skin (six partials) and liquid (the same, the pitch falling as it starts: liquid 1,
        // oct how far above the note it starts, part the part of the decay it takes to come down).
        // annad1: metal, two stacks of three, the upper two of each modulating the phase of the lowest.
        // Zyxi runs it at twice the sample rate; here it runs at the sample rate, so a partial that
        // would pass the top of the band is faded out, and the fold aliases more.
        2.do({ arg metal;
        SynthDef("annad"++metal,{
            arg hz=110,fromhz=110,glide=0,amp=1,pan=0,liquid=0,oct=2,part=0.12,spread=0.2,morph=0,harm=0.4,
                att=0,decay=0.35,fold=0.15,cutoff=135,res=0,filtered=0,bend=0;
            var sr=SampleRate.ir;
            var sp=spread.clip(0,1),mo=Lag.kr(morph.clip(0,1),0.01),ha=harm.clip(0,1),fo=Lag.kr(fold.clip(0,1),0.01);
            var rise=Select.kr(att>0,[0.0004,att*att*0.15]);
            var up=EnvGen.ar(Env.new([0,1],[rise]));
            var note=(hz*Lag.kr(bend,0.01).midiratio).clip(8,12000)*EnvGen.kr(Env.new([(fromhz/hz).max(0.001),1],[glide],\exp));
            var pitch=note*(2**(oct*liquid*EnvGen.ar(Env.new([1,0.0001],[9.21*((decay*part)+0.004)],\exp))));
            var ratio,level,tau,e,osc,sum,top,total,norm,nz,ck,noiseAmt,noiseTau,click,x,dyn,pulseAmt,snd,fl;
            ratio=6.collect({ arg k;
                if (metal==1,{
                    [1,1.41,2.83,1.34,1.97,3.61][k]*(1+(sp*if(k%3==0,{ if(k==0,{0},{0.62}) },{ 1.4+(0.37*k) })));
                },{
                    1+(k*(1+(sp*0.9)))+([0,0.19,-0.13,0.31,-0.27,0.43][k]*sp*(1+(k*0.5)));
                });
            });
            // the second comes in over the first part of harmonic, the rest over the part after it
            level=6.collect({ arg k;
                if (k==0,{ 1 },{ if(k==1,{ (ha/0.35).clip(0,1) },{ ((ha-0.25)/0.75).clip(0,1) })*(0.85-(0.09*k)) });
            });
            // (the decay is the time to 40 dB down; the higher ones are shorter)
            tau=6.collect({ arg k; decay/4.6*if(k==0,{ 1 },{ (0.25+(0.75*ha))/(1+(0.45*k)) }) });
            e=6.collect({ arg k; level[k]*up*EnvGen.ar(Env.new([1,1,0.0001],[rise,9.21*tau[k]],\exp)) });
            if (metal==1,{
                sum=Mix.fill(2,{ arg st;
                    var c=st*3;
                    var inc=(pitch*ratio[c]/sr).min(0.45);
                    var mod=((SinOsc.ar((pitch*ratio[c+1]).min(sr*0.45))*e[c+1])+(SinOsc.ar((pitch*ratio[c+2]).min(sr*0.45))*e[c+2]))*(0.4+(ha*5.5))*0.16;
                    annadWave.((Phasor.ar(0,inc,0,1)+mod).wrap(0,1),inc,mo)*e[0];
                });
                top=e[0];
                total=2;
            },{
                sum=Mix.fill(6,{ arg k;
                    var inc=pitch*ratio[k]/sr;
                    annadWave.(Phasor.ar(0,inc.min(0.45),0,1),inc.min(0.45),mo)*e[k]*(1-((inc-0.4)/0.05).clip(0,1));
                });
                top=e.reduce(\max);
                total=level.sum;
            });
            norm=1/total.max(1).sqrt;
            // the hit: below 0 on the attack row a burst of noise, at 0 a click
            noiseAmt=Select.kr(att<0,[if(metal==1,{0.08},{0}),att.neg]);
            noiseTau=0.012+(0.05*att.neg.max(0));
            nz=BHiPass.ar(WhiteNoise.ar,1800+(2500*sp),1/0.7)*noiseAmt*EnvGen.ar(Env.new([1,0.0001],[9.21*noiseTau],\exp));
            click=1-(att.abs*4).clip(0,1);
            ck=click*0.6*EnvGen.ar(Env.new([1,0.0001],[9.21*0.0012],\exp));
            // the fold: the sum is pushed past a threshold and turned back at it; in the top quarter a
            // pulse made of the signal's own crossings is mixed in
            x=(((sum*norm)+(nz*1.4)+ck)*(1+(fo*fo*9))).fold2(1);
            pulseAmt=((fo-0.75)*4).clip(0,1)*0.45;
            x=x+(pulseAmt*((((sum>=0)*2)-1)-(x*0.5)));
            // the fold took the dynamics away: the envelopes give them back, the more the harder it folds
            dyn=(top+nz.abs+ck).clip(0,1);
            x=x*(1+((dyn-1)*(fo*1.6).clip(0,1)))/(1+(fo*0.6));
            snd=LeakDC.ar(x,1-(2pi*12/sr))*0.5;
            // a low-pass behind it all, the cutoff a note (not as a kit, and not all the way up with no resonance)
            fl=MoogFF.ar(snd,Lag.kr(cutoff,0.01).midicps.min(18000),Lag.kr(res.clip(0,1),0.01)*3.95)*(1+res.clip(0,1));
            snd=Select.ar(K2A.ar(filtered),[snd,fl])*amp;
            Line.kr(0,1,rise+(max(decay/4.6,noiseTau)*9)+0.02,doneAction:2);
            percOut.(Pan2.ar(snd,Lag.kr(pan,0.01)));
        }).add;
        });

        // hringir, for now: a stand-in for Zyxi's resonator (which is on the code of Rings). A short
        // burst into eight partials. structure: how far the partials are from harmonics; brightness: how
        // loud and how long the upper ones are; damping: how long it rings (up: longer); position:
        // where it is struck, which takes partials away. The model row is kept and not heard.
        SynthDef("hringir",{
            arg hz=220,amp=1,pan=0,structure=0.25,brightness=0.5,damping=0.5,position=0.3,bend=0;
            var f=(hz*Lag.kr(bend,0.01).midiratio).clip(8,12000);
            var st=structure.clip(0,1),br=brightness.clip(0,1),po=position.clip(0.02,0.98);
            var ring=0.08*(60**damping.clip(0,1));
            var exc=LPF.ar(WhiteNoise.ar*EnvGen.ar(Env.perc(0.0005,0.008)),(400*(2**(br*5.5))).min(18000))+Impulse.ar(0);
            var snd=Mix.fill(8,{ arg k;
                var n=k+1;
                var pf=f*(n**(1+(st*0.7)));
                Ringz.ar(exc,pf.min(SampleRate.ir*0.45),ring/(1+(k*(1.2-br))))*(n*po*pi).sin.abs/(n**(1.6-br))*(pf<(SampleRate.ir*0.45));
            })*0.07*amp;
            DetectSilence.ar(snd+Impulse.ar(0),0.0003,0.1,doneAction:2);
            percOut.(Pan2.ar(snd,Lag.kr(pan,0.01))*levelMakeup[\hringir].dbamp);
        }).add;

        SynthDef("kick", { |basefreq = 40, ratio = 6, sweeptime = 0.05, preamp = 1, amp = 1,
            decay1 = 0.3, decay1L = 0.8, decay2 = 0.15, clicky=0.0, out|
            var snd;
            var    fcurve = EnvGen.kr(Env([basefreq * ratio, basefreq], [sweeptime], \exp)),
            env = EnvGen.kr(Env([clicky,1, decay1L, 0], [0.0,decay1, decay2], -4), doneAction: Done.freeSelf),
            sig = SinOsc.ar(fcurve, 0.5pi, preamp).distort * env ;
            snd = (sig*amp).tanh!2;
            Out.ar(\outtrack.kr(0),snd);Out.ar(\out.kr(0),\compressible.kr(0)*(1-\sendreverb.kr(0))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0))*(1-\sendreverb.kr(0))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0)*snd);Out.ar(\outflanger.kr(0),\sendflanger.kr(0)*snd);Out.ar(\outdelay.kr(0),\senddelay.kr(0)*snd);
        }).send(context.server);

        SynthDef(\main, {
            arg outBus=0,inBusNSC,inSC,inDelay,lpshelf=60,lpgain=0,sidechain_mult=2,compress_thresh=0.1,compress_level=0.1,compress_attack=0.01,compress_release=1,inBus,
            tape_buf,tape_slow=0,tape_stretch=0,delay_bufs=#[0,1],delay_time=0.25,delay_feedback=0.5,
            djf=0,djres=0,djtype=0,
            delay_mode=1,delay_type=1,delay_pitch=12,delay_wow=0,delay_saturation=0,delay_tone=100,
            eq_low=0,eq_mid=0,eq_mid_freq=1000,eq_high=0,
            limiter=1,limiter_ceiling= -0.3,limiter_release=0.1;
            var snd,sndSC,sndNSC,sndDelay,tapePosRec,tapePosStretch,local,djLow,djHigh,djRes,djRq,djBw,djGain,djLp,djHp,djType,djMix;
            var pong,waver,dtime,round,shifted,sat,satDrive,satMix,tone,toneCoef,sendMono,limCeil,limEnv,limited;
            snd=In.ar(inBus,2);
            sndNSC=In.ar(inBusNSC,2);
            sndSC=In.ar(inSC,2);
            sndDelay=In.ar(inDelay,2);

            snd = Compander.ar(snd, (sndSC*sidechain_mult),
                compress_thresh, 1, compress_level,
                compress_attack, compress_release);
            snd = snd + sndNSC;

            // tape delay
            // delay_mode 2, ping pong: the send goes in on the left as one, and each side feeds the other
            // (no turning then: the sides stay apart)
            pong = Lag.kr(delay_mode>1.5,0.02);
            local = LocalIn.ar(2);
            local = OnePole.ar(local,0.4);
            local = OnePole.ar(local, -0.08);
            // repeat tone: one more low-pass each time round, from 400 Hz at 0 %; at 100 % only the
            // tape's own darkening
            tone = (delay_tone/100).clip(0,1);
            toneCoef = (tone<0.995)*((2pi.neg*400*(50**tone)/SampleRate.ir).exp);
            local = OnePole.ar(local,Lag.kr(toneCoef,0.05));
            local = Rotate2.ar(local[0],local[1],0.2*(1-pong));
            // wow and flutter: the tape's speed wavers, slowly by up to 1 % and quickly by up to 0.3 %
            waver = Lag.kr((delay_wow/100).clip(0,1),0.1);
            dtime = (Lag.kr(delay_time) + (waver*((SinOsc.ar(0.55)*(0.01/(2pi*0.55))) + (SinOsc.ar(6.3)*(0.003/(2pi*6.3)))))).max(0.001);
            local = BufDelayL.ar(delay_bufs,local,dtime,mul:EnvGen.ar(Env.new([1,0.1,0.1,1],[0.01,0.01,0.01]),Trig.kr(Changed.kr(delay_time))));
            local = LeakDC.ar(local);
            // the send goes in at full level (the first echo as loud as the send); only the repeats are turned
            // down, each by the feedback gain, so the feedback time sets just the tail's length
            round = local*Clip.kr((36.neg.dbamp.log/(delay_feedback/delay_time+1)).exp,0,0.99999);
            // delay_type 2, pitch: what goes round is moved by an interval each time, so the repeats climb or fall
            shifted = PitchShift.ar(round,0.1,delay_pitch.clip(-24,24).midiratio,0,0.002);
            round = round + ((shifted-round)*Lag.kr(delay_type>1.5,0.02));
            // saturation: the tape takes only so much, and what goes round is pushed into it
            sat = (delay_saturation/100).clip(0,1);
            satDrive = 1+(sat*11);
            satMix = (sat*10).clip(0,1);
            round = round + ((((round*satDrive).tanh/satDrive)-round)*satMix);
            sendMono = (sndDelay[0]+sndDelay[1])*0.7071;
            LocalOut.ar([
                ((round[0]+sndDelay[0])*(1-pong)) + ((round[1]+sendMono)*pong),
                ((round[1]+sndDelay[1])*(1-pong)) + (round[0]*pong)
            ]);
            snd = snd + local;

            snd = LeakDC.ar(snd);
            // snd = RHPF.ar(snd,60,0.707);
            snd=BLowShelf.ar(snd, lpshelf, 1, lpgain);

            // // tape
            tapePosRec=Phasor.ar(end:BufFrames.ir(tape_buf));
            BufWr.ar(snd,tape_buf,tapePosRec);
            // tape slow
            snd = SelectX.ar(VarLag.kr(tape_slow>0,1,warp:\sine),[snd,PlayBuf.ar(2,tape_buf,Lag.kr(1/(tape_slow+1),1),startPos:tapePosRec-10,loop:1,trigger:Trig.kr(tape_slow>0))]);

            // reduce stereo spread in the bass: below 200 Hz mono. A Linkwitz-Riley crossover (two
            // Butterworth stages each side) adds back up flat; the mono part is (L+R)/2, so a centred
            // sound keeps its level. (A single stage with Pan2 gave -8 dB at 200-300 Hz and +3 dB below.)
            snd = BHiPass.ar(BHiPass.ar(snd,200,2.sqrt),200,2.sqrt)
                + (BLowPass.ar(BLowPass.ar((snd[0]+snd[1])*0.5,200,2.sqrt),200,2.sqrt)!2);

            // the EQ of everything: low under 100 Hz, high over 8 kHz, mid a bell at eq_mid_freq; a band
            // at 0 dB changes nothing
            snd = BLowShelf.ar(snd,100,1,Lag.kr(eq_low.clip(-18,18),0.1));
            snd = BPeakEQ.ar(snd,Lag.kr(eq_mid_freq.clip(100,10000),0.1),1/0.7,Lag.kr(eq_mid.clip(-18,18),0.1));
            snd = BHiShelf.ar(snd,8000,1,Lag.kr(eq_high.clip(-18,18),0.1));

            // DJ filter, as on the M8: one knob, djf -1..1. 0 is off, below 0 the low side, above 0 the
            // high side. djtype 0: low-pass/high-pass, 1: low-pass/band-stop, 2: band-stop/high-pass.
            // djres 0-1: resonance (band-stop: narrower). Last in the chain, so it takes the reverb,
            // delay and flanger with it.
            // The knob glides at an even speed (off to full in 100 ms), so a jump moves the cutoff in
            // small steps instead of mostly in the first few ms, and doesn't click. The cutoff sweeps
            // the whole audible range (20 kHz-20 Hz low-pass, 20 Hz-20 kHz high-pass: full is almost
            // silent). Resonance turns the filtered sound down so its peak doesn't clip.
            djf = Slew.kr(djf.clip(-1,1),10,10);
            djType = djtype.round;
            djLow = djf.neg.clip(0,1);
            djHigh = djf.clip(0,1);
            djRes = Lag.kr(djres.clip(0,1),0.05);
            djRq = djRes.linexp(0,1,1.41,0.1);
            djBw = djRes.linlin(0,1,2,0.3);
            djGain = (djRq/1.41).pow(0.5);
            djLp = djLow.linexp(0,1,20000,20);
            djHp = djHigh.linexp(0,1,20,20000);
            // a linear crossfade from the dry sound in the first 5%: the two are nearly the same signal,
            // so an equal-power one (SelectX) would bump the level 3 dB on the way in
            djMix = Select.ar(djType>1.5,[BLowPass.ar(snd,djLp,djRq)*djGain,BBandStop.ar(snd,djLp.min(16000),djBw)]);
            snd = snd + ((djMix - snd) * K2A.ar((djLow*20).clip(0,1)));
            djMix = Select.ar((djType-1).abs<0.5,[BHiPass.ar(snd,djHp,djRq)*djGain,BBandStop.ar(snd,djHp.clip(30,16000),djBw)]);
            snd = snd + ((djMix - snd) * K2A.ar((djHigh*20).clip(0,1)));

            // the limiter, last of all (limiter 2: on): it looks 2 ms ahead, turns the mix down to the
            // ceiling and lets go over limiter_release seconds; nothing gets past the ceiling. Off: the
            // mix as it is, not delayed.
            limCeil = limiter_ceiling.clip(-24,0).dbamp;
            limEnv = Amplitude.ar(max(snd[0].abs,snd[1].abs),0.0004,limiter_release.clip(0.005,2));
            limited = (DelayN.ar(snd,0.004,0.002)*(limCeil/limEnv.max(limCeil))).clip2(limCeil);
            snd = [Select.ar(limiter>1.5,[snd[0],limited[0]]),Select.ar(limiter>1.5,[snd[1],limited[1]])];

            Out.ar(outBus,snd*EnvGen.ar(Env.new([0,1],[1])));
        }).send(context.server);

        SynthDef(\pad1, {
            var snd;
            snd = SawDPW.ar(\freq.kr(440) * ((-3..2) * 0.05).midiratio * [1, 2, 1, 4, 1, 2]);
            snd = Splay.ar(snd);
            snd = MoogFF.ar(snd, XLine.kr(100,rrand(6000,\lpf.kr(18000)),\duration.kr(1)*(1/\swell.kr(1))), 0);
            snd = snd * EnvGen.ar(Env.asr(\attack.kr(0.5), 1.0, \release.kr(0.5)),\gate.kr(1) * ToggleFF.kr(1-TDelay.kr(DC.kr(1),\duration.kr(1))),doneAction:2);
            snd = Balance2.ar(snd[0], snd[1], \pan.kr(0,0.05));
            snd = snd * -10.dbamp * \amp.kr(1);
            snd = snd * EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2); // voice stealing: 20 ms fade
            snd = snd * Lag.kr(\vol.kr(1),0.02); // live track volume
            Out.ar(\out.kr(0),\compressible.kr(1,0.05)*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.05)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(1,0.05))*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outtrack.kr(0),snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.05)*snd);
            Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);
            Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.05)*snd);
        }).send(context.server);

        SynthDef("reverb0", {
            Out.ar(0,Silent.ar());
        }).send(context.server);

        // flanger, a send effect: the voices' flanger sends come in on \in, the delayed copy goes out on
        // \out, where it meets their dry sound. rate: Hz. depth: 0-1 of the delay. delay: ms, the
        // centre. feedback: -0.95..0.95 (below 0 hollower). width: 0-1, the right LFO's phase (1 = half
        // a cycle). gate 0 fades it out and pauses it: idle while no track sends to it.
        // type 2 chorus and 3 ensemble, after the ones in Mutable Instruments' Rings (MIT, Emilie
        // Gillet), written out in UGens. Chorus: the send as one, two taps a side around 25 and 17 ms,
        // moved up to 8 ms at 0.2 and 0.26 Hz. Ensemble: each side three taps at 21 ms (two of its own,
        // one of the other side), moved by three LFOs a third of a turn apart, slow (0.75 Hz) with a
        // tenth as much fast (6.6 Hz) on top. Each gives its own sound only, at the send's level.
        SynthDef("flanger", {
            arg in=0,out=0,gate=1,rate=0.25,depth=0.7,delay=3,feedback=0.5,width=0.5,level=1,
            type=1,chorus_depth=0.5,ensemble_depth=0.5;
            var snd,lfo,dt,fb,env,dry,mono,cd,ed,chorus,ens,emod;
            env = EnvGen.kr(Env.asr(0.05,1,0.5),gate,doneAction:1);
            snd = In.ar(in,2);
            dry = snd;
            mono = (dry[0]+dry[1])*0.5;
            cd = Lag.kr(chorus_depth.clip(0,1),0.1)*0.008;
            chorus = [
                (DelayC.ar(mono,0.05,0.025+(SinOsc.ar(0.2)*cd)) + DelayC.ar(mono,0.05,0.016667+(SinOsc.ar(0.26)*cd)))*0.5,
                (DelayC.ar(mono,0.05,0.016667+(SinOsc.ar(0.2,0.5pi)*cd)) + DelayC.ar(mono,0.05,0.025+(SinOsc.ar(0.26,0.5pi)*cd)))*0.5
            ];
            ed = Lag.kr(ensemble_depth.clip(0,1),0.1)*(128/48000);
            emod = 3.collect({ arg k; (SinOsc.ar(0.754,k*2pi/3)*ed) + (SinOsc.ar(6.576,k*2pi/3)*ed*0.1) + (1024/48000) });
            ens = [
                (DelayC.ar(dry[0],0.05,emod[0]) + DelayC.ar(dry[0],0.05,emod[1]) + DelayC.ar(dry[1],0.05,emod[2]))*0.33,
                (DelayC.ar(dry[1],0.05,emod[0]) + DelayC.ar(dry[1],0.05,emod[1]) + DelayC.ar(dry[0],0.05,emod[2]))*0.33
            ];
            fb = Lag.kr(feedback.clip(-0.95,0.95),0.1);
            lfo = SinOsc.ar(Lag.kr(rate.clip(0.01,20),0.1),[0,Lag.kr(width.clip(0,1),0.1)*pi]);
            dt = (Lag.kr(delay.clip(0.1,12),0.1)/1000)*(1+(Lag.kr(depth.clip(0,1),0.1)*0.95*lfo));
            // a comb with feedback fb: decay time = delay * log(0.001) / log(|fb|), its sign the feedback's
            snd = CombC.ar(snd,0.03,dt,dt*(0.001.log/fb.abs.max(0.001).log)*((fb>=0)*2-1));
            snd = LeakDC.ar(snd)*(1-(fb*fb)).sqrt; // the comb's loudness kept about even
            snd = [Select.ar((type-1).round.clip(0,2),[snd[0],chorus[0],ens[0]]),Select.ar((type-1).round.clip(0,2),[snd[1],chorus[1],ens[1]])];
            Out.ar(out,snd*env*Lag.kr(level,0.05));
        }).send(context.server);

        // FVerb, the reverb zxcvbn had: Jean Pierre Cimalando's stereo take on Dattorro's plate
        // (https://github.com/jpcima/fverb, BSD-2-Clause), written out here in SuperCollider UGens
        // from its Faust source (fverb.dsp), so there is no plugin to compile. With the modulation
        // off it matches the compiled Fverb UGen sample for sample; with it on, the delay moves by
        // cubic interpolation instead of Faust's crossfade (the same decay, slightly brighter).
        // No clicks when a setting changes: every one glides (50 ms; predelay 100 ms, through an
        // interpolating delay), and the modulated allpasses run their delay and gain at control
        // rate, so SC ramps both together through each block instead of stepping the gain.
        // Before it, as in zxcvbn: 30 ms of delay and the shimmer (1, 2 and 3 octaves up).
        // decay arrives in seconds and becomes FVerb's percent as zxcvbn did it: 100*exp(-1.1/s).
        // mod depth is in ms (FVerb's unit), predelay in ms.
        SynthDef("reverb1", {
            arg shimmer=0.15,predelay=0,input_amount=100,input_lowpass_cutoff=10000,
            input_highpass_cutoff=100,input_diffusion_1=75,input_diffusion_2=62.5,
            tail_density=70,decay=4,damping=5500,modulator_frequency=1,modulator_depth=1.2;
            var sr = SampleRate.ir;
            var bs = (SampleRate.ir * ControlDur.ir).round; // the block size: LocalIn is this late
            var t = { |x| x / 29761 };                   // FVerb's reference samples (29761 Hz) to seconds
            var n = { |s| (s * sr).floor };              // whole samples, as Faust's int(SR*t)
            var secs = { |k| (k + 0.5) / sr };           // a delay time DelayN / AllpassN read as k samples
            var gT60 = { |d, g| g.sign * (-3 * d / log10(g.abs)) }; // SC's decay time for allpass gain g
            // Faust's fi.allpass_comb(N, aN), (aN + z^-N) / (1 + aN z^-N): SC's allpass with gain -aN
            var ap = { |sig, s, aN| var d = secs.(n.(s)); AllpassN.ar(sig, s + 0.002, d, gT60.(d, aN.neg)) };
            var fixed = { |sig, s, less=0| DelayN.ar(sig, s + 0.002, secs.(n.(s) - less)) };
            var lpCoef = { |f| exp(-2pi * f / sr) };
            var lpf = { |sig, f| OnePole.ar(sig, lpCoef.(f)) };
            var hpf = { |sig, f| var p = lpCoef.(f); FOS.ar(sig, 0.5 * (1 + p), -0.5 * (1 + p), p) };
            // the tank's modulated allpasses: whole samples at rest, the LFO moves them by up to modt.
            // delay and decay time both control rate: AllpassC ramps the delay and the gain together
            // through the block (an audio-rate delay would step the gain at each block instead)
            var mod = { |sig, s, o, modt, g|
                var d = (n.(s) / sr) + (o * modt);
                AllpassC.ar(sig, s + 0.011, d, gT60.(d, g.neg))
            };
            var lag = 0.05; // every setting glides this long: steps from a key or a knob don't click
            var snd, snd2, ing, id1, id2, dd1, dr, dd2, modt, osc, inL, inR, fb;
            var a1, b1, c1, a2, b2, c2, outL, outR;

            snd = In.ar(\in.kr(0), 2);
            snd2 = DelayN.ar(snd, 0.03, 0.03);
            shimmer = Lag.kr(shimmer, lag);
            snd2 = snd2 + PitchShift.ar(snd, 0.13, 2,0,1,1*shimmer/2);
            snd2 = snd2 + PitchShift.ar(snd, 0.1, 4,0,1,0.5*shimmer/2);
            snd2 = snd2 + PitchShift.ar(snd, 0.1, 8,0,1,0.125*shimmer/2);

            ing = Lag.kr(input_amount.clip(0, 100) * 0.01, lag);
            id1 = Lag.kr(input_diffusion_1.clip(0, 100) * 0.01, lag);
            id2 = Lag.kr(input_diffusion_2.clip(0, 100) * 0.01, lag);
            dd1 = Lag.kr(tail_density.clip(0, 100) * 0.01, lag);
            dr = Lag.kr((exp(-1.1 / decay.max(0.01))).clip(0, 1), lag);
            dd2 = (dr + 0.15).clip(0.25, 0.5);
            modt = Lag.kr(modulator_depth.clip(0, 10) * 1e-3, lag);
            input_lowpass_cutoff = Lag.kr(input_lowpass_cutoff.clip(1, 20000), lag);
            input_highpass_cutoff = Lag.kr(input_highpass_cutoff.clip(1, 20000), lag);
            damping = Lag.kr(damping.clip(10, 20000), lag);
            predelay = Lag.kr(predelay.clip(0, 1000) * 1e-3, 0.1); // glides: a jump would click

            // before the tank: predelay, tone, four allpasses (left and right slightly apart)
            inL = DelayC.ar(snd2[0] * ing, 1.01, predelay);
            inR = DelayC.ar(snd2[1] * ing, 1.01, predelay);
            inL = hpf.(lpf.(inL, input_lowpass_cutoff), input_highpass_cutoff);
            inR = hpf.(lpf.(inR, input_lowpass_cutoff), input_highpass_cutoff);
            inL = ap.(ap.(ap.(ap.(inL, 1.03 * t.(142), id1), 0.97 * t.(107), id1), 0.97 * t.(379), id2), 1.03 * t.(277), id2);
            inR = ap.(ap.(ap.(ap.(inR, 0.97 * t.(142), id1), 1.03 * t.(107), id1), 1.03 * t.(379), id2), 0.97 * t.(277), id2);

            // the tank: two branches, each feeding the other. LocalIn is one block late: the feedback
            // delays are that much shorter, less the one sample Faust's letrec puts in each crossing
            fb = LocalIn.ar(2);
            osc = SinOsc.kr(modulator_frequency.clip(0.01, 4), [0, 0.5pi]);
            a1 = mod.(inL + (fixed.(fb[1], t.(3720), bs - 1) * dr), t.(762), osc[0], modt, dd1.neg);
            b1 = lpf.(fixed.(a1, t.(4453)), damping);
            c1 = ap.(b1 * dr, t.(1800), dd2.neg);
            a2 = mod.(inR + (fixed.(fb[0], t.(3163), bs - 1) * dr), t.(908), osc[1], modt, dd1.neg);
            b2 = lpf.(fixed.(a2, t.(4217)), damping);
            c2 = ap.(b2 * dr, t.(2656), dd2.neg);
            LocalOut.ar([c1, c2]);

            // the output: seven taps a side
            outL = 0.6 * (fixed.(a2, t.(266)) + fixed.(a2, t.(2974)) - fixed.(b2, t.(1913)) + fixed.(c2, t.(1996))
                - fixed.(a1, t.(1990)) - fixed.(b1, t.(187)) - fixed.(c1, t.(1066)));
            outR = 0.6 * (fixed.(a1, t.(353)) + fixed.(a1, t.(3627)) - fixed.(b1, t.(1228)) + fixed.(c1, t.(2673))
                - fixed.(a2, t.(2111)) - fixed.(b2, t.(335)) - fixed.(c2, t.(121)));

            snd = LeakDC.ar([outL, outR]);
            Out.ar(\out.kr(0),\compressible.kr(0,0.05)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.05))*snd);
        }).send(context.server);

        (1..2).do({arg ch;
        SynthDef("slice0"++ch,{
            arg amp=0, buf=0, rate=1, pos=0, drive=1, compression=0, gate=1, duration=100000, pan=0, send_pos=0, filter=0, attack=0.01,release=0.01;
            var snd,snd2;
            // the read position starts at pos as an offset. A reset to pos (Impulse.kr(0) as Phasor's
            // trigger) only happens on SuperCollider 3.12 (the norns): from 3.13 Impulse starts at 1,
            // so Phasor sees no rise and every slice played from 0
            var snd_pos = (Phasor.ar(
                trig: 0,
                rate: Lag.kr(rate,0.01) * BufRateScale.ir(buf), // live rate glides
                start: 0,
                end: BufFrames.ir(buf),
            ) + (pos / BufDur.ir(buf) * BufFrames.ir(buf))).wrap(0,BufFrames.ir(buf));
            pan=Lag.kr(pan,0.05);drive=Lag.kr(drive,0.05);compression=Lag.kr(compression,0.05);filter=Lag.kr(filter,0.05); // live values glide
            SendReply.kr(Impulse.kr(10)*(send_pos>0),'/position',[snd_pos / BufFrames.ir(buf) * BufDur.ir(buf),send_pos]);
            snd = BufRd.ar(ch,buf,snd_pos,interpolation:4);
            snd = snd * Env.asr(attack, 1, release).ar(Done.freeSelf, gate * ToggleFF.kr(1-TDelay.kr(DC.kr(1),duration)) );
            snd=Pan2.ar(snd,0.0);
            snd=Pan2.ar(snd[0],1.neg+(2*pan))+Pan2.ar(snd[1],1+(2*pan));
            snd=Balance2.ar(snd[0],snd[1],pan);

            // fx
            snd = SelectX.ar(\decimate.kr(0).lag(0.01), [snd, Latch.ar(snd, Impulse.ar(LFNoise2.kr(0.3).exprange(1000,16e3)))]);

            // drive
            snd2 = (snd * 30.dbamp).tanh * -10.dbamp;
            snd2 = BHiShelf.ar(BLowShelf.ar(snd2, 500, 1, -10), 3000, 1, -10);
            snd2 = (snd2 * 10.dbamp).tanh * -10.dbamp;
            snd2 = BHiShelf.ar(BLowShelf.ar(snd2, 500, 1, 10), 3000, 1, 10);
            snd2 = snd2 * -10.dbamp;

            snd = SelectX.ar(drive,[snd,snd2]);

            snd = Compander.ar(snd,snd,compression,0.5,clampTime:0.01,relaxTime:0.01);

            // DJ filter (as extIn)
            snd = snd + ((BLowPass.ar(snd,filter.neg.clip(0,1).linexp(0,1,20000,20),1.41)-snd)*(filter.neg*20).clip(0,1));
            snd = snd + ((BHiPass.ar(snd,filter.clip(0,1).linexp(0,1,20,20000),1.41)-snd)*(filter*20).clip(0,1));
            snd = snd * amp;

            snd = snd * EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2); // voice stealing: 20 ms fade
            snd = snd * Lag.kr(\vol.kr(1),0.02); // live track volume
            Out.ar(\outtrack.kr(0),snd/10);Out.ar(\out.kr(0),\compressible.kr(0,0.05)*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.05)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.05))*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.05)*snd);Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.05)*snd);
        }).send(context.server);
        });


        (1..2).do({arg ch;
        SynthDef("slice1"++ch,{
            arg amp=0, buf=0, rate=1, pos=0, drive=1, compression=0, gate=1, duration=100000, pan=0, send_pos=0, filter=0, attack=0.01,release=0.01;
            var snd,snd2;
            // the read position starts at pos as an offset. A reset to pos (Impulse.kr(0) as Phasor's
            // trigger) only happens on SuperCollider 3.12 (the norns): from 3.13 Impulse starts at 1,
            // so Phasor sees no rise and every slice played from 0
            var snd_pos = (Phasor.ar(
                trig: 0,
                rate: Lag.kr(rate,0.01) * BufRateScale.ir(buf), // live rate glides
                start: 0,
                end: BufFrames.ir(buf),
            ) + (pos / BufDur.ir(buf) * BufFrames.ir(buf))).wrap(0,BufFrames.ir(buf));
            pan=Lag.kr(pan,0.05);drive=Lag.kr(drive,0.05);compression=Lag.kr(compression,0.05);filter=Lag.kr(filter,0.05); // live values glide
            SendReply.kr(Impulse.kr(10)*(send_pos>0),'/position',[snd_pos / BufFrames.ir(buf) * BufDur.ir(buf),send_pos]);
            snd = WarpZ.ar(ch,buf,snd_pos/BufFrames.ir(buf),windowSize:0.25,overlaps:8,interp:4);
            snd = snd * Env.asr(attack, 1, release).ar(Done.freeSelf, gate * ToggleFF.kr(1-TDelay.kr(DC.kr(1),duration)) );
            snd=Pan2.ar(snd,0.0);
            snd=Pan2.ar(snd[0],1.neg+(2*pan))+Pan2.ar(snd[1],1+(2*pan));
            snd=Balance2.ar(snd[0],snd[1],pan);

            // fx
            snd = SelectX.ar(\decimate.kr(0).lag(0.01), [snd, Latch.ar(snd, Impulse.ar(LFNoise2.kr(0.3).exprange(1000,16e3)))]);

            // drive
            snd2 = (snd * 30.dbamp).tanh * -10.dbamp;
            snd2 = BHiShelf.ar(BLowShelf.ar(snd2, 500, 1, -10), 3000, 1, -10);
            snd2 = (snd2 * 10.dbamp).tanh * -10.dbamp;
            snd2 = BHiShelf.ar(BLowShelf.ar(snd2, 500, 1, 10), 3000, 1, 10);
            snd2 = snd2 * -10.dbamp;

            snd = SelectX.ar(drive,[snd,snd2]);

            snd = Compander.ar(snd,snd,compression,0.5,clampTime:0.01,relaxTime:0.01);

            // DJ filter (as extIn)
            snd = snd + ((BLowPass.ar(snd,filter.neg.clip(0,1).linexp(0,1,20000,20),1.41)-snd)*(filter.neg*20).clip(0,1));
            snd = snd + ((BHiPass.ar(snd,filter.clip(0,1).linexp(0,1,20,20000),1.41)-snd)*(filter*20).clip(0,1));
            snd = snd * amp;

            snd = snd * EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2); // voice stealing: 20 ms fade
            snd = snd * Lag.kr(\vol.kr(1),0.02); // live track volume
            Out.ar(\outtrack.kr(0),snd/10);Out.ar(\out.kr(0),\compressible.kr(0,0.05)*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.05)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.05))*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.05)*snd);Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.05)*snd);
        }).send(context.server);
        });

        // clip: loops loopstart..loopend (seconds) until released, from offset seconds into the loop.
        // The loop point crossfades over 10 ms (equal power): in the last 10 ms before the end, a
        // second head reads the 10 ms just before the start, so the wrap lands on it without a click.
        // rate: song tempo / the sample's bpm. loopstart and loopend can move while it plays.
        (1..2).do({arg ch;
        SynthDef("clip"++ch,{
            arg amp=1, buf=0, rate=1, loopstart=0, loopend=1, offset=0, pan=0, filter=0,
                attack=0.005, release=0.2, gate=1, mute=0, watch=0;
            var snd, ph, u, len, xf, ls, le;
            var sr=BufSampleRate.ir(buf);
            var frames=BufFrames.ir(buf);
            ls=(loopstart*sr).clip(0,frames-2);
            le=(loopend*sr).clip(ls+2,frames);
            len=le-ls;
            xf=(0.01*sr).min(len/4);
            // the read position in the loop, from 0 (see slice0 on why it's an offset and not a reset)
            ph=(Phasor.ar(0,Lag.kr(rate,0.01)*BufRateScale.ir(buf),0,len)+(offset*sr)).wrap(0,len);
            u=((ph-(len-xf))/xf).clip(0,1); // 0 until the crossfade, 1 at the loop end
            snd=(BufRd.ar(ch,buf,ls+ph,0,4)*cos(u*0.5pi))+(BufRd.ar(ch,buf,(ls+ph-len).max(0),0,4)*sin(u*0.5pi));
            // the playhead for the sample screen: watch is the instrument number
            SendReply.kr(Impulse.kr(10)*(watch>0),'/position',[A2K.kr(ls+ph)/sr,watch]);
            snd = snd * Env.asr(attack, 1, release).ar(Done.freeSelf, gate);
            snd = snd * (1-Lag.kr(mute,0.02)); // a muted track's clip keeps looping, silent
            pan=Lag.kr(pan,0.05);
            snd=Pan2.ar(snd,0.0);
            snd=Pan2.ar(snd[0],1.neg+(2*pan))+Pan2.ar(snd[1],1+(2*pan));
            snd=Balance2.ar(snd[0],snd[1],pan);
            snd = SelectX.ar(\decimate.kr(0).lag(0.01), [snd, Latch.ar(snd, Impulse.ar(LFNoise2.kr(0.3).exprange(1000,16e3)))]);
            filter=Lag.kr(filter,0.05);
            // DJ filter (as extIn)
            snd = snd + ((BLowPass.ar(snd,filter.neg.clip(0,1).linexp(0,1,20000,20),1.41)-snd)*(filter.neg*20).clip(0,1));
            snd = snd + ((BHiPass.ar(snd,filter.clip(0,1).linexp(0,1,20,20000),1.41)-snd)*(filter*20).clip(0,1));
            snd = snd * amp;
            snd = snd * EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2); // voice stealing, restart, stop all: 20 ms fade
            snd = snd * Lag.kr(\vol.kr(1),0.02); // live track volume
            Out.ar(\outtrack.kr(0),snd/10);Out.ar(\out.kr(0),\compressible.kr(0,0.05)*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outsc.kr(0),\compressing.kr(0,0.05)*snd);
            Out.ar(\outnsc.kr(0),(1-\compressible.kr(0,0.05))*(1-\sendreverb.kr(0,0.05))*snd);
            Out.ar(\outreverb.kr(0),\sendreverb.kr(0,0.05)*snd);Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);Out.ar(\outdelay.kr(0),\senddelay.kr(0,0.05)*snd);
        }).send(context.server);
        });


        context.server.sync;
        buses.put("busCompressible",Bus.audio(s,2));
        buses.put("busNotCompressible",Bus.audio(s,2));
        buses.put("busCompressing",Bus.audio(s,2));
        buses.put("busDelay",Bus.audio(s,2));
        buses.put("busReverb",Bus.audio(s,2));
        buses.put("busFlanger",Bus.audio(s,2));
        10.do({ arg i;
            buses.put("bus"++i,Bus.audio(s,2));
        });
        context.server.sync;

        mx = MxSamplesZyx(Server.default,100,buses.at("busCompressible").index,buses.at("busNotCompressible").index,buses.at("busCompressing"),buses.at("busReverb"),buses.at("busFlanger"),buses.at("busDelay"));
        context.server.sync;
        syns.put("main",Synth.new(\main,[\tape_buf,bufs.at("tape"),\outBus,0,\sidechain_mult,8,\inBus,buses.at("busCompressible"),\inBusNSC,buses.at("busNotCompressible"),\inSC,buses.at("busCompressing"),\delay_bufs,bufsDelay,\inDelay,buses.at("busDelay")]));
        NodeWatcher.register(syns.at("main"));
        context.server.sync;
        this.reverbOn(0);
        context.server.sync;
        // voices -> reverb -> flanger -> main
        syns.put("flanger",Synth.new("flanger",[\in,buses.at("busFlanger"),\out,buses.at("busNotCompressible"),\gate,0],syns.at("main"),\addBefore));
        syns.at("flanger").run(false);
        NodeWatcher.register(syns.at("flanger"));
        context.server.sync;

        // the LFOs: paused until lfo_set gives one a target
        lfoGroup=Group.head(context.server.defaultGroup);
        8.do({ arg i;
            var t=(i+1).asString;
            var g=Group.tail(lfoGroup);
            var bs=Array.fill(4,{ Bus.control(s,1) });
            lfoGroups.put(t,g);
            lfoBus.put(t,bs);
            lfoArg.put(t,Array.newClear(4));
            lfoLast.put(t,Array.fill(4,{ [0,0,1] }));
            lfoSyn.put(t,Array.fill(4,{ arg j;
                var syn=Synth.new("zlfo",[\out,bs[j].index],g);
                syn.run(false);
                syn
            }));
        });
        context.server.sync;

        syns.put("audioInL",Synth.new("defAudioIn",[ch:0,
            out: buses.at("busCompressible"),
            outsc: buses.at("busCompressing"),
            outnsc: buses.at("busNotCompressible"),
            outreverb: buses.at("busReverb"),outflanger: buses.at("busFlanger"),outdelay: buses.at("busDelay"),
            outdelay: buses.at("busDelay"),
            compressible: 0,
            compressing: 0,
            pan:-1], syns.at("reverb"), \addBefore));
        syns.put("audioInR",Synth.new("defAudioIn",[ch:1,
            out: buses.at("busCompressible"),
            outsc: buses.at("busCompressing"),
            outnsc: buses.at("busNotCompressible"),
            outreverb: buses.at("busReverb"),outflanger: buses.at("busFlanger"),outdelay: buses.at("busDelay"),
            outdelay: buses.at("busDelay"),
            compressible: 0,
            compressing: 0,
            pan:1], syns.at("reverb"), \addBefore));
        NodeWatcher.register(syns.at("audioInR"));
        NodeWatcher.register(syns.at("audioInL"));

        context.server.sync;

        this.addCommand("main_set","sf",{ arg msg;
            var k=msg[1];
            var v=msg[2];
            if (syns.at("main").notNil,{
                if (syns.at("main").isRunning,{
                    this.dbg("Main: setting",k,v);
                    syns.at("main").set(k.asString,v);
                });
            });
        });

        // a live value for every voice the track has sounding, except where a shortcode locked it
        this.addCommand("track_set","ssf",{ arg msg;
            var id=msg[1].asString;
            var k=msg[2].asSymbol;
            var v=msg[3];
            if (live.at(id).isNil,{
                live.put(id,IdentityDictionary.new);
            });
            live.at(id).put(k,v);
            if (voices.at(id).notNil and: { lfoArg.at(id).isNil or: { lfoArg.at(id).includes(k).not } },{
                voices.at(id).do({ arg syn;
                    var l=locks.at(syn);
                    if (l.isNil or: { l.includes(k).not },{
                        syn.set(k,v);
                    });
                });
            });
        });

        // an LFO's settings: it moves arg ("-" = none) on the track's voices, except notes whose
        // shortcodes locked it. A changed arg: voices on the old one get its plain value back, the
        // track's voices connect to the new one.
        this.addCommand("lfo_set","siiffiifffifsifffff",{ arg msg;
            var t=msg[1].asString;
            var i=msg[2].asInteger-1;
            var a=msg[13].asSymbol;
            if (lfoSyn.at(t).notNil and: { i>=0 } and: { i<4 },{
                var syn=lfoSyn.at(t)[i];
                var old=lfoArg.at(t)[i];
                var last=lfoLast.at(t)[i];
                if (a=='-',{ a=nil; });
                if (old.notNil and: { old!=a },{
                    var plain=this.lfoPlain(last);
                    this.lfoVoices(t,old,{ arg v; v.set(old,plain); });
                });
                syn.set(\shape,msg[3],\pulses,msg[4],\amount,msg[5],\up,msg[6],\mode,msg[7],
                    \center,msg[8],\lo,msg[9],\hi,msg[10],\conv,msg[11],\mul,msg[12],
                    \kind,msg[14],\atk,msg[15],\hld,msg[16],\dec,msg[17],\sus,msg[18],\rel,msg[19]);
                lfoLast.at(t)[i]=[msg[11],msg[8],msg[12]];
                if (a.notNil and: { old!=a },{
                    this.lfoVoices(t,a,{ arg v; v.map(a,lfoBus.at(t)[i]); });
                });
                lfoArg.at(t)[i]=a;
                syn.run(a.notNil);
            });
        });

        // an LFO's centre moved (knobs, edits; for volume the track volume too)
        this.addCommand("lfo_center","siffff",{ arg msg;
            var t=msg[1].asString;
            var i=msg[2].asInteger-1;
            if (lfoSyn.at(t).notNil and: { i>=0 } and: { i<4 },{
                lfoSyn.at(t)[i].set(\center,msg[3],\lo,msg[4],\hi,msg[5],\mul,msg[6]);
                lfoLast.at(t)[i][1]=msg[3];
                lfoLast.at(t)[i][2]=msg[6];
            });
        });

        this.addCommand("lfo_tempo","f",{ arg msg;
            if (lfoGroup.notNil,{ lfoGroup.set(\bpm,msg[1]); });
        });

        // the transport started: every LFO restarts
        this.addCommand("lfo_reset","",{ arg msg;
            if (lfoGroup.notNil,{ lfoGroup.set(\t_reset,1); });
        });

        this.addCommand("debug","i",{ arg msg;
            debug=msg[1]>0;
            MxSamplesZyx.debug=debug;
        });

        this.addCommand("audionin_set","ssf",{ arg msg;
            var lr=msg[1];
            var key=msg[2];
            var val=msg[3];
            this.dbg("audioIn"++lr,key,val);
            syns.at("audioIn"++lr).set(key,val);
        });

        this.addCommand("reverb_set","sf",{ arg msg;
            var key=msg[1];
            var val=msg[2];
            this.dbg("padFx: putting",key,val);
            syns.at("reverb").set(key,val);
        });

        this.addCommand("slice_off","s",{ arg msg;
            var id=msg[1];
            if (syns.at(id).notNil,{
                if (syns.at(id).isRunning,{
                    syns.at(id).set(\gate,0);
                });
            });
        });

        this.addCommand("slice_on","ssffffffffffffffffffffffffs",{ arg msg;
            var id=msg[1];
            var filename=msg[2];
            var db=msg[3];
            var db_add=msg[4];
            var pan=msg[5];
            var rate=msg[6];
            var pitch=msg[7];
            var pos=msg[8];
            var duration_slice=msg[9];
            var duration_total=msg[10];
            var retrig=msg[11];
            var gate=msg[12];
            var filter=msg[13];
            var decimate=msg[14];
            var compressible=msg[15];
            var compressing=msg[16];
            var send_reverb=msg[17];
            var drive=msg[18];
            var compression=msg[19];
            var send_pos=msg[20];
            var attack=msg[21];
            var release=msg[22];
            var stretch=msg[23];
            var sendFlanger=msg[24];
            var sendDelay=msg[25];
            var vol=msg[26];
            var locked=this.lockSet(msg[27]);
            var track=id.asString.split($_)[0].asString;
            var db_first=db+db_add;
            var do_stretch=0;
            var duration = 0.003;
            duration = (duration_slice * gate / (retrig + 1));
            if(duration < 0.003,{
                duration = 0.003;
            });
            if (stretch>0,{
                do_stretch=1;
            });
            if (retrig>0,{
                db_first=db;
                if (db_add>0,{
                    db_first=db-(db_add*retrig);
                    db=db_first;
                })
            });
            // ["duration_slice",duration_slice,"duration_total",duration_total,"retrig",retrig].postln;
            if (bufs.at(filename).notNil,{
                if (syns.at(id).notNil,{
                    if (syns.at(id).isRunning,{
                        syns.at(id).set(\gate,0);
                    });
                });
                this.lfoTrig(track);
                syns.put(id,Synth.new("slice"++do_stretch++bufs.at(filename).numChannels, this.withLfo(track,[
                    out: buses.at("busCompressible"),
                    outsc: buses.at("busCompressing"),
                    outnsc: buses.at("busNotCompressible"),
                    outreverb: buses.at("busReverb"),outflanger: buses.at("busFlanger"),outdelay: buses.at("busDelay"),
                    compressible: compressible,
                    compressing: compressing,
                    sendreverb: send_reverb,
                    buf: bufs.at(filename),
                    attack: attack,
                    release: release,
                    amp: db_first.dbamp,
                    pan: pan,
                    filter: filter,
                    rate: rate*pitch.midiratio/(1+stretch),
                    pos: pos,
                    duration: duration,
                    decimate: decimate,
                    drive: drive,
                    compression: compression,
                    send_pos: send_pos,
                    sendflanger: sendFlanger,
                    senddelay: sendDelay,
                    outtrack: buses.at("bus"++track),
                    vol: vol,
                ],locked), syns.at("reverb"), \addBefore));
                this.addVoice(track,syns.at(id),locked);
                if (retrig>0,{
                    Routine {
                        (retrig).do{ arg i;
                            (duration_total/ (retrig+1) ).wait;
                            this.lfoTrig(track);
                            syns.put(id,Synth.new("slice"++do_stretch++bufs.at(filename).numChannels, this.withLfo(track,this.withLive(track,[
                                out: buses.at("busCompressible"),
                                outsc: buses.at("busCompressing"),
                                outnsc: buses.at("busNotCompressible"),
                                outreverb: buses.at("busReverb"),outflanger: buses.at("busFlanger"),outdelay: buses.at("busDelay"),
                                sendreverb: send_reverb,
                                compressible: compressible,
                                compressing: compressing,
                                buf: bufs.at(filename),
                                pan: pan,
                                attack: attack,
                                release: release,
                                amp: (db+(db_add*(i+1))).dbamp,
                                rate: rate*((pitch.sign)*(i+1)+pitch).midiratio/(1+stretch),
                                duration: duration,
                                filter: filter,
                                pos: pos,
                                decimate: decimate,
                                drive: drive,
                                compression: compression,
                                send_pos: send_pos,
                                sendflanger: sendFlanger,
                                senddelay: sendDelay,
                                outtrack: buses.at("bus"++track),
                                vol: vol,
                            ],locked),locked), syns.at("reverb"), \addBefore));
                            this.addVoice(track,syns.at(id),locked);
                        };
                        NodeWatcher.register(syns.at(id));
                    }.play;
                 },{
                    NodeWatcher.register(syns.at(id));
                });
            });
        });

        this.addCommand("melodic_off","s",{ arg msg;
            var id=msg[1];
            this.dbg("melodic_off",id);
            if (syns.at(id).notNil,{
                if (syns.at(id).isRunning,{
                    this.dbg("gating off");
                    syns.at(id).set(\gate,0);
                });
            });
        });

        // the 7 after the locks: mode (1 sample, 2 wavetable, 3 granular), position 0-1, cycle length in
        // frames, grain size in seconds, density a second, spray 0-1, pitch spread in semitones
        this.addCommand("melodic_on","ssfffffffffffffffffffffffsfffffff",{ arg msg;
            var id=msg[1];
            var filename=msg[2];
            var db=msg[3];
            var db_add=msg[4];
            var pan=msg[5];
            var pitch=msg[6];
            var sampleStart=msg[7];
            var sampleIn=msg[8];
            var sampleOut=msg[9];
            var sampleEnd=msg[10];
            var duration=msg[11];
            var filter=msg[12];
            var gate=msg[13];
            var retrig=msg[14];
            var compressible=msg[15];
            var compressing=msg[16];
            var send_reverb=msg[17];
            var watch=msg[18];
            var attack=msg[19];
            var release=msg[20];
            var monophonic_release=msg[21];
            var drive=msg[22];
            var sendFlanger=msg[23];
            var sendDelay=msg[24];
            var vol=msg[25];
            var locked=this.lockSet(msg[26]);
            var mode=msg[27].asInteger;
            var def=["playerInOut","wavetable","granular"].at((mode-1).clip(0,2));
            var extra=if(mode>1,{[position: msg[28], cyc: msg[29], grainsize: msg[30], density: msg[31], spray: msg[32], pspread: msg[33]]},{[]});
            var track=id.asString.split($_)[0].asString;
            var db_first=db+db_add;
            if (retrig>0,{
                db_first=db;
            });
            if (bufs.at(filename).notNil,{
                var buf=bufs.at(filename);
                if (monophonic_release>0,{
                    if (syns.at(id).notNil,{
                        if (syns.at(id).isRunning,{
                            syns.at(id).set(\gate_release,monophonic_release);
                            syns.at(id).set(\gate_done,0);
                        });
                    });
                });
                this.lfoTrig(track);
                syns.put(id,Synth.new(def++buf.numChannels, this.withLfo(track,[
                    out: buses.at("busCompressible"),
                    outsc: buses.at("busCompressing"),
                    outnsc: buses.at("busNotCompressible"),
                    outreverb: buses.at("busReverb"),outflanger: buses.at("busFlanger"),outdelay: buses.at("busDelay"),
                    sendreverb: send_reverb,
                    compressible: compressible,
                    compressing: compressing,
                    buf: buf,
                    amp: db_first.dbamp,
                    pan: pan,
                    filter: filter,
                    pitch: pitch,
                    sampleStart: sampleStart,
                    sampleIn: sampleIn,
                    sampleOut: sampleOut,
                    sampleEnd: sampleEnd,
                    duration: (duration * gate / (retrig + 1)),
                    watch: watch,
                    attack: attack,
                    release: release,
                    drive: drive,
                    sendflanger: sendFlanger,
                    senddelay: sendDelay,
                    outtrack: buses.at("bus"++track),
                    vol: vol,
                ]++extra,locked), syns.at("reverb"), \addBefore));
                this.addVoice(track,syns.at(id),locked);
                if (retrig>0,{
                    if ((duration/ (retrig+1))>0.01, {
                        Routine {
                            (retrig).do{ arg i;
                                (duration/ (retrig+1) ).wait;
                                this.lfoTrig(track);
                                syns.put(id,Synth.new(def++buf.numChannels, this.withLfo(track,this.withLive(track,[
                                    out: buses.at("busCompressible"),
                                    outsc: buses.at("busCompressing"),
                                    outnsc: buses.at("busNotCompressible"),
                                    outreverb: buses.at("busReverb"),outflanger: buses.at("busFlanger"),outdelay: buses.at("busDelay"),
                                    sendreverb: send_reverb,
                                    compressible: compressible,
                                    compressing: compressing,
                                    buf: buf,
                                    amp: (db+(db_add*(i+1))).dbamp,
                                    duration: (duration * gate / (retrig + 1)),
                                    pan: pan,
                                    filter: filter,
                                    pitch: pitch,
                                    sampleStart: sampleStart,
                                    sampleIn: sampleIn,
                                    sampleOut: sampleOut,
                                    sampleEnd: sampleEnd,
                                    watch: watch,
                                    attack: attack,
                                    release: release,
                                    drive: drive,
                                    sendflanger: sendFlanger,
                                    senddelay: sendDelay,
                                    outtrack: buses.at("bus"++track),
                                    vol: vol,
                                ]++extra,locked),locked), syns.at("reverb"), \addBefore));
                                this.addVoice(track,syns.at(id),locked);
                            };
                            NodeWatcher.register(syns.at(id));
                        }.play;
                    });
                 },{
                    NodeWatcher.register(syns.at(id));
                });
            });
        });


        // a MIDI instrument's external input on a track (lib/track.lua track:ext_update). input:
        // 1 in L, 2 in R, 3 in L+R. One per track: a new one replaces it (the old fades out).
        // track, input (3: both), pan, filter, drive, compressible, compressing, sendreverb, senddelay,
        // sendflanger, vol, mute: 12 (lib/track.lua track:ext_update)
        this.addCommand("ext_on","siffffffffff",{ arg msg;
            var track=msg[1].asString;
            var input=msg[2];
            var key=("ext"++track);
            var old=syns.at(key);
            var syn;
            if (old.notNil,{
                extSyns.remove(old);
                old.set(\gate,0);
            });
            syn=Synth.new(if(input>=3,{"extIn2"},{"extIn1"}), this.withLfo(track,[
                out: buses.at("busCompressible"),
                outsc: buses.at("busCompressing"),
                outnsc: buses.at("busNotCompressible"),
                outreverb: buses.at("busReverb"),outflanger: buses.at("busFlanger"),outdelay: buses.at("busDelay"),
                ch: if(input==2,{1},{0}),
                pan: msg[3],
                filter: msg[4],
                drive: msg[5],
                compressible: msg[6],
                compressing: msg[7],
                sendreverb: msg[8],
                senddelay: msg[9],
                sendflanger: msg[10],
                vol: msg[11],
                mute: msg[12],
                outtrack: buses.at("bus"++track),
            ],nil), syns.at("reverb"), \addBefore);
            NodeWatcher.register(syn);
            syns.put(key,syn);
            extSyns.add(syn);
            syn.onFree({
                extSyns.remove(syn);
                if (syns.at(key)===syn,{
                    syns.removeAt(key);
                });
            });
            this.addVoice(track,syn,nil);
        });

        // the length of the note about to start, in seconds: when its ADSR envelopes release
        this.addCommand("lfo_len","sf",{ arg msg;
            var g=lfoGroups.at(msg[1].asString);
            if (g.notNil,{ g.set(\len,msg[2]); });
        });

        // a MIDI note on a track with an external input: its LFOs in retrig, hold and once restart
        this.addCommand("lfo_trig","s",{ arg msg;
            this.lfoTrig(msg[1].asString);
        });

        this.addCommand("ext_off","s",{ arg msg;
            var key=("ext"++msg[1].asString);
            var syn=syns.at(key);
            if (syn.notNil,{
                syns.removeAt(key);
                syn.set(\gate,0);
            });
        });

        // clip (lib/track.lua track:clip_start): key is the track id, or "audition" for the sample
        // screen's listen loop; track routes it (bus, LFOs, voice list). One loop per key: a new one
        // replaces it, the old one fading out in 20 ms. A sample still loading starts when it's read.
        this.addCommand("clip_on","sssfffffffffffffffffsf",{ arg msg;
            var key=("clip"++msg[1].asString);
            var track=msg[2].asString;
            var filename=msg[3];
            var db=msg[4], rate=msg[5], loopstart=msg[6], loopend=msg[7], offset=msg[8];
            var attack=msg[9], release=msg[10], filter=msg[11], decimate=msg[12], pan=msg[13];
            var compressible=msg[14], compressing=msg[15];
            var sendReverb=msg[16], sendDelay=msg[17], sendFlanger=msg[18];
            var vol=msg[19], mute=msg[20];
            var locked=this.lockSet(msg[21]);
            var watch=msg[22];
            var start={ arg buf;
                var syn;
                var old=syns.at(key);
                if (old.notNil,{
                    old.set(\kill,1); // one just started may not be "running" yet: no isRunning check
                });
                this.lfoTrig(track);
                syn=Synth.new("clip"++buf.numChannels, this.withLfo(track,[
                    out: buses.at("busCompressible"),
                    outsc: buses.at("busCompressing"),
                    outnsc: buses.at("busNotCompressible"),
                    outreverb: buses.at("busReverb"),outflanger: buses.at("busFlanger"),outdelay: buses.at("busDelay"),
                    compressible: compressible,
                    compressing: compressing,
                    sendreverb: sendReverb,
                    senddelay: sendDelay,
                    sendflanger: sendFlanger,
                    buf: buf,
                    amp: db.dbamp,
                    rate: rate,
                    loopstart: loopstart,
                    loopend: loopend,
                    offset: offset,
                    attack: attack,
                    release: release,
                    filter: filter,
                    decimate: decimate,
                    pan: pan,
                    mute: mute,
                    watch: watch,
                    outtrack: buses.at("bus"++track),
                    vol: vol,
                ],locked), syns.at("reverb"), \addBefore);
                NodeWatcher.register(syn);
                syns.put(key,syn);
                syn.onFree({
                    if (syns.at(key)===syn,{
                        syns.removeAt(key);
                    });
                });
                this.addVoice(track,syn,locked);
            };
            if (bufs.at(filename).notNil,{
                start.value(bufs.at(filename));
            },{
                Buffer.read(context.server,filename,action:{ arg buf;
                    bufs.put(filename,buf);
                    start.value(buf);
                });
            });
        });

        // the clip fades out over its release; a clip_on right after starts a new one beside it
        this.addCommand("clip_off","s",{ arg msg;
            var key=("clip"++msg[1].asString);
            var syn=syns.at(key);
            if (syn.notNil,{
                syns.removeAt(key);
                syn.set(\gate,0);
            });
        });

        // the sample screen moved a clip's markers: the playing loop takes them now
        this.addCommand("clip_loop","sff",{ arg msg;
            var syn=syns.at("clip"++msg[1].asString);
            if (syn.notNil,{
                syn.set(\loopstart,msg[2],\loopend,msg[3]);
            });
        });

        this.addCommand("kick","ffffffffffffff",{arg msg;
            var basefreq=msg[1];
            var ratio=msg[2];
            var sweeptime=msg[3];
            var preamp=msg[4];
            var amp=msg[5].dbamp;
            var decay1=msg[6];
            var decay1L=msg[7];
            var decay2=msg[8];
            var clicky=msg[9];
            var compressing=msg[10];
            var compressible=msg[11];
            var send_reverb=msg[12];
            var sendFlanger=msg[13];
            var sendDelay=msg[14];
            Synth.new("kick",[
                basefreq: basefreq,
                ratio: ratio,
                sweeptime: sweeptime,
                preamp: preamp,
                amp: amp,
                decay1: decay1,
                decay1L: decay1L,
                decay2: decay2,
                clicky: clicky,
                out: buses.at("busCompressible"),
                outsc: buses.at("busCompressing"),
                outnsc: buses.at("busNotCompressible"),
                outreverb: buses.at("busReverb"),outflanger: buses.at("busFlanger"),outdelay: buses.at("busDelay"),
                compressible: compressible,
                compressing: compressing,
                sendreverb: send_reverb,
                sendflanger: sendFlanger,
                senddelay: sendDelay,
            ],syns.at("reverb"),\addBefore);
        });

        //only for infinipad? might be good to rename it...
        this.addCommand("note_on","ffffffffffsffffs",{ arg msg;
            var note=msg[1];
            var amp=msg[2].dbamp;
            var attack=msg[3];
            var release=msg[4];
            var duration=msg[5];
            var swell=msg[6];
            var sendreverb=msg[7];
            var pan=msg[8];
            var lpf=msg[9].midicps;
            var sendFlanger=msg[10];
            var track_id=msg[11];
            var sendDelay=msg[12];
            var compressible=msg[13];
            var compressing=msg[14];
            var vol=msg[15];
            var locked=this.lockSet(msg[16]);
            1.do{ arg i;
                // per track, so the same note on two pad tracks doesn't cut the other one off
                var id=track_id.asString++"_pad_"++note.asString;
                if (syns.at(id).notNil,{
                    if (syns.at(id).isRunning,{
                        syns.at(id).set(\gate,0);
                    });
                });
                this.lfoTrig(track_id);
                syns.put(id,Synth.new("pad1", this.withLfo(track_id,[
                    freq: note.midicps,
                    amp: amp,
                    attack: attack,
                    release: release,
                    duration: duration,
                    swell: swell,
                    sendreverb: sendreverb,
                    senddelay: sendDelay,
                    pan: pan,
                    lpf: lpf,
                    sendflanger: sendFlanger,
                    out: buses.at("busCompressible"),
                    outsc: buses.at("busCompressing"),
                    outnsc: buses.at("busNotCompressible"),
                    compressible: compressible,
                    compressing: compressing,
                    vol: vol,
                    outtrack: buses.at("bus"++track_id),
                    outreverb: buses.at("busReverb"),
                    outflanger: buses.at("busFlanger"),
                    outdelay: buses.at("busDelay"),
                ],locked),
                syns.at("reverb"),\addBefore));
                NodeWatcher.register(syns.at(id));
                this.addVoice(track_id,syns.at(id),locked);
                nons.put(track_id++note.floor,syns.at(id));
            };
        });


        this.addCommand("passersby_note_on","ffffffffffffffffffffsffffffffffffs",{ arg msg;
            var envType=msg[1]-1;
            var note=msg[2];
            var amp=msg[3];
            var peak=msg[4];
            var pan=msg[5];
            var attack=msg[6];
            var decay=msg[7];
            // msg[8]: wave shape, unused
            var waveFolds=msg[9];
            var fm1Ratio=msg[10];
            var fm2Ratio=msg[11];
            var fm1Amount=msg[12];
            var fm2Amount=msg[13];
            var glide = msg[14];
            var duration=msg[15];
            var sendCompressible=msg[16];
            var sendCompressing=msg[17];
            var sendReverb=msg[18];
            var lpf=msg[19].midicps;
            var monophonic_release=msg[20];
            var id=msg[21].asString;
            var sendFlanger=msg[22];
            var retrig=msg[23];
            var sendDelay=msg[24];
            var aux_amt=msg[25];
            var aux_rel=msg[26];
            var aux_fold=msg[27];
            var aux_fm1=msg[28];
            var aux_fm2=msg[29];
            var aux_hz=msg[30];
            var lastnote=msg[31];
            var bendRatio=msg[32];
            var vol=msg[33];
            var locked=this.lockSet(msg[34]);
            var syn;
            var synth;


            if (envType==0,
            {
                synth = "passersby_lpg";
            },
            {
                synth = "passersby_asr";
            }
            );
             if (monophonic_release>0,{
                if (syns.at(id).notNil,{
                    if (syns.at(id).isRunning,{   
                        syns.at(id).set("gate_release",monophonic_release);
                        syns.at(id).set("gate_done",1);
                    });
                });
            });
            this.lfoTrig(id);
            syn=Synth.new(synth,this.withLfo(id,[
                hz: note.midicps,
                lasthz: lastnote.midicps,
                amp: amp.dbamp,
                peak: peak,
                pan: pan,
                attack: attack,
                release: decay,
                gate_release: decay,
                waveFolds: waveFolds,
                fm1Ratio: fm1Ratio,
                fm2Ratio: fm2Ratio,
                fm1Amount: fm1Amount,
                fm2Amount: fm2Amount,
                auxEnvAmt: aux_amt,
                auxEnvRel: aux_rel,
                auxEnvFold: aux_fold,
                auxEnvfm1: aux_fm1,
                auxEnvfm2: aux_fm2,
                auxEnvhz: aux_hz,
                pitchBendRatio: bendRatio,
                glide: glide,
                duration: (duration / (retrig + 1)),
                out: buses.at("busCompressible"),
                outsc: buses.at("busCompressing"),
                outnsc: buses.at("busNotCompressible"),
                outreverb: buses.at("busReverb"),outflanger: buses.at("busFlanger"),outdelay: buses.at("busDelay"),
                compressible: sendCompressible,
                compressing: sendCompressing,
                sendreverb: sendReverb,
                senddelay: sendDelay,
                sendflanger: sendFlanger,
                outtrack: buses.at("bus"++id),
                vol: vol,
            ],locked),syns.at("reverb"),\addBefore);
            this.addVoice(id,syn,locked);
            
            

            if (retrig>0,{
                if ((duration/ (retrig+1))>0.01, {
                    Routine {
                        (retrig).do{ arg i;
                            (duration/ (retrig+1) ).wait;
                            syn.set("gate_release",monophonic_release+0.05);
                            syn.set("gate_done",1);
                            this.lfoTrig(id);
                            syn=Synth.new(synth, this.withLfo(id,this.withLive(id,[
                                hz: note.midicps,
                                lasthz: lastnote.midicps,
                                amp: amp.dbamp,
                                peak: peak,
                                pan: pan,
                                attack: attack,
                                release: decay,
                                gate_release: decay,
                                waveFolds: waveFolds,
                                fm1Ratio: fm1Ratio,
                                fm2Ratio: fm2Ratio,
                                fm1Amount: fm1Amount,
                                fm2Amount: fm2Amount,
                                auxEnvAmt: aux_amt,
                                auxEnvRel: aux_rel,
                                auxEnvFold: aux_fold,
                                auxEnvfm1: aux_fm1,
                                auxEnvfm2: aux_fm2,
                                auxEnvhz: aux_hz,
                                pitchBendRatio: bendRatio,
                                glide: glide,
                                duration: (duration / (retrig + 1)),
                                out: buses.at("busCompressible"),
                                outsc: buses.at("busCompressing"),
                                outnsc: buses.at("busNotCompressible"),
                                outreverb: buses.at("busReverb"),outflanger: buses.at("busFlanger"),outdelay: buses.at("busDelay"),
                                compressible: sendCompressible,
                                compressing: sendCompressing,
                                sendreverb: sendReverb,
                                senddelay: sendDelay,
                                sendflanger: sendFlanger,
                                outtrack: buses.at("bus"++id),
                                vol: vol,
                            ],locked),locked), syns.at("reverb"), \addBefore);
                            this.addVoice(id,syn,locked);
                        };
                    }.play;
                });
            });
            NodeWatcher.register(syn);
            if (monophonic_release>0,{
                syns.put(id,syn);
            });
            nons.put(id++note.floor,syn); 
        }); 

        // einradda (lib/track.lua play_fn[TYPE_EINRADDA]). mono release > 0 fades the track's previous
        // note; x retrigs play the note again in equal parts of its length
        this.addCommand("einradda_note_on","sfffffffffffffffffffffffffffffs",{ arg msg;
            var id=msg[1].asString;
            var note=msg[2], lastnote=msg[3], db=msg[4], glide=msg[5], bend=msg[6], duration=msg[7];
            var saw=msg[8], pulse=msg[9], pw=msg[10], sub=msg[11], subtype=msg[12], noise=msg[13];
            var cutoff=msg[14], res=msg[15], envamt=msg[16], keyfollow=msg[17], drive=msg[18];
            var attack=msg[19], decay=msg[20], sustain=msg[21], release=msg[22], pan=msg[23];
            var compressible=msg[24], compressing=msg[25], sendReverb=msg[26], sendDelay=msg[27];
            var monophonic_release=msg[28], retrig=msg[29], vol=msg[30];
            var locked=this.lockSet(msg[31]);
            var hit=duration/(retrig+1);
            var args={[
                hz: note.midicps, lasthz: lastnote.midicps, amp: db.dbamp, glide: glide, bend: bend,
                duration: hit, saw: saw, pulse: pulse, pw: pw, sub: sub, subtype: subtype, noise: noise,
                cutoff: cutoff, res: res, envamt: envamt, keyfollow: keyfollow, drive: drive,
                attack: attack, decay: decay, sustain: sustain, release: release, gate_release: release,
                pan: pan,
                out: buses.at("busCompressible"), outsc: buses.at("busCompressing"),
                outnsc: buses.at("busNotCompressible"), outreverb: buses.at("busReverb"),
                outflanger: buses.at("busFlanger"), outdelay: buses.at("busDelay"),
                compressible: compressible, compressing: compressing,
                sendreverb: sendReverb, senddelay: sendDelay,
                outtrack: buses.at("bus"++id), vol: vol,
            ]};
            var syn;
            if (monophonic_release>0,{
                if (syns.at(id).notNil,{
                    if (syns.at(id).isRunning,{
                        syns.at(id).set("gate_release",monophonic_release);
                        syns.at(id).set("gate_done",1);
                    });
                });
            });
            this.lfoTrig(id);
            syn=Synth.new("einradda",this.withLfo(id,args.value,locked),syns.at("reverb"),\addBefore);
            this.addVoice(id,syn,locked);
            if (retrig>0 and: { hit>0.01 },{
                Routine {
                    retrig.do{
                        hit.wait;
                        syn.set("gate_release",monophonic_release.max(0.01));
                        syn.set("gate_done",1);
                        this.lfoTrig(id);
                        syn=Synth.new("einradda",this.withLfo(id,this.withLive(id,args.value,locked),locked),syns.at("reverb"),\addBefore);
                        NodeWatcher.register(syn);
                        this.addVoice(id,syn,locked);
                        if (monophonic_release>0,{
                            syns.put(id,syn);
                        });
                        nons.put(id++note.floor,syn);
                    };
                }.play;
            });
            NodeWatcher.register(syn);
            if (monophonic_release>0,{
                syns.put(id,syn);
            });
            nons.put(id++note.floor,syn);
        });

        // synk (lib/track.lua play_fn[TYPE_SYNK]): 1 track, 2 note, 3 the note before (the glide starts
        // there), 4 dB, 5 glide s, 6 bend, 7 duration s, 8 model 1-16, 9 timbre, 10 color, 11 cutoff (a
        // note), 12 resonance, 13-16 attack, decay, sustain, release, 17 pan, 18 compressible,
        // 19 compressing, 20 reverb send, 21 delay send, 22 mono release s, 23 retrigs, 24 vol, 25 locks.
        // One voice a track: a new note fades the one before out over the mono release (5 ms at least)
        this.addCommand("synk_note_on","sfffffffffffffffffffffffs",{ arg msg;
            var id=msg[1].asString;
            var note=msg[2], lastnote=msg[3], db=msg[4], glide=msg[5], bend=msg[6], duration=msg[7];
            var model=msg[8].round.clip(1,16).asInteger;
            var def="synk"++model;
            var monophonic_release=msg[22].max(0.005), retrig=msg[23];
            var locked=this.lockSet(msg[25]);
            var hit=duration/(retrig+1);
            var args={[
                hz: note.midicps, lasthz: lastnote.midicps, amp: db.dbamp, glide: glide, bend: bend,
                duration: hit, timbre: msg[9], color: msg[10], cutoff: msg[11], res: msg[12],
                attack: msg[13], decay: msg[14], sustain: msg[15], release: msg[16], gate_release: msg[16],
                pan: msg[17],
                out: buses.at("busCompressible"), outsc: buses.at("busCompressing"),
                outnsc: buses.at("busNotCompressible"), outreverb: buses.at("busReverb"),
                outflanger: buses.at("busFlanger"), outdelay: buses.at("busDelay"),
                compressible: msg[18], compressing: msg[19],
                sendreverb: msg[20], senddelay: msg[21],
                outtrack: buses.at("bus"++id), vol: msg[24],
            ]};
            var syn;
            var cut={
                if (syns.at(id).notNil,{
                    if (syns.at(id).isRunning,{
                        syns.at(id).set("gate_release",monophonic_release);
                        syns.at(id).set("gate_done",1);
                    });
                });
            };
            cut.value;
            this.lfoTrig(id);
            syn=Synth.new(def,this.withLfo(id,args.value,locked),syns.at("reverb"),\addBefore);
            this.addVoice(id,syn,locked);
            NodeWatcher.register(syn);
            syns.put(id,syn);
            nons.put(id++note.floor,syn);
            if (retrig>0 and: { hit>0.01 },{
                Routine {
                    retrig.do{
                        hit.wait;
                        cut.value;
                        this.lfoTrig(id);
                        syn=Synth.new(def,this.withLfo(id,this.withLive(id,args.value,locked),locked),syns.at("reverb"),\addBefore);
                        NodeWatcher.register(syn);
                        this.addVoice(id,syn,locked);
                        syns.put(id,syn);
                        nons.put(id++note.floor,syn);
                    };
                }.play;
            });
        });

        // thrir (lib/track.lua play_fn[TYPE_THRIR]). Mono: a new note cuts the one before. slide > 0 and
        // the track's thrir voice still sounding: that voice glides to the new note instead (no new
        // envelopes), and is now the new note's for engine.note_off. The track holds the note before a
        // slide until it comes (track:thrir_slide_gap), so the voice is still open then. Its voice is kept under id++"thrir",
        // so a track that changed type never slides into another type's voice.
        this.addCommand("thrir_note_on","sfffffffffffffffffffffs",{ arg msg;
            var id=msg[1].asString;
            var note=msg[2], lastnote=msg[3], db=msg[4], slide=msg[5], slidetime=msg[6], wave=msg[7];
            var cutoff=msg[8], res=msg[9], envmod=msg[10], decay=msg[11], accent=msg[12], acclevel=msg[13];
            var drive=msg[14], duration=msg[15], pan=msg[16], compressible=msg[17], compressing=msg[18];
            var sendReverb=msg[19], sendDelay=msg[20], vol=msg[21], keyfollow=msg[22];
            var locked=this.lockSet(msg[23]);
            var key=id++"thrir";
            var old=syns.at(key);
            var syn;
            if (slide>0 and: { old.notNil } and: { old.isRunning },{
                old.set(\slidetime,slidetime,\hz,note.midicps,\duration,duration,\t_hold,1,\accent,accent);
                nons.removeAt(id++lastnote.floor);
                nons.put(id++note.floor,old);
            },{
                if (old.notNil,{
                    if (old.isRunning,{
                        old.set("gate_release",0.012);
                        old.set("gate_done",1);
                    });
                });
                this.lfoTrig(id);
                syn=Synth.new("thrir",this.withLfo(id,[
                    hz: note.midicps, slidetime: slidetime, amp: db.dbamp, wave: wave,
                    cutoff: cutoff, res: res, envmod: envmod, decay: decay, accent: accent, acclevel: acclevel,
                    drive: drive, keyfollow: keyfollow,
                    duration: duration, pan: pan,
                    out: buses.at("busCompressible"), outsc: buses.at("busCompressing"),
                    outnsc: buses.at("busNotCompressible"), outreverb: buses.at("busReverb"),
                    outflanger: buses.at("busFlanger"), outdelay: buses.at("busDelay"),
                    compressible: compressible, compressing: compressing,
                    sendreverb: sendReverb, senddelay: sendDelay,
                    outtrack: buses.at("bus"++id), vol: vol,
                ],locked),syns.at("reverb"),\addBefore);
                NodeWatcher.register(syn);
                syns.put(key,syn);
                this.addVoice(id,syn,locked);
                nons.put(id++note.floor,syn);
            });
        });

        // trom: one hit. mono release > 0 cuts the hit before (the hardware is one voice).
        // retrig: x on a note, the hits spread over the note's duration.
        this.addCommand("trom_note_on","sfffffffffffffffffffffffs",{ arg msg;
            var id=msg[1].asString;
            var note=msg[2], db=msg[3], vel=msg[4], bend=msg[5], mode=msg[6], width=msg[7];
            var sweep=msg[8], sweepdir=msg[9], sweepspeed=msg[10], decay=msg[11];
            var lfodepth=msg[12], lfospeed=msg[13], lfoshape=msg[14], sh=msg[15], pan=msg[16];
            var compressible=msg[17], compressing=msg[18], sendReverb=msg[19], sendDelay=msg[20];
            var monophonic_release=msg[21], retrig=msg[22], duration=msg[23], vol=msg[24];
            var locked=this.lockSet(msg[25]);
            var hit=duration/(retrig+1);
            var args={[
                hz: note.midicps, amp: db.dbamp, vel: vel, bend: bend, mode: mode, width: width,
                sweep: sweep, sweepdir: sweepdir, sweepspeed: sweepspeed, decay: decay,
                lfodepth: lfodepth, lfospeed: lfospeed, lfoshape: lfoshape, sh: sh, pan: pan,
                out: buses.at("busCompressible"), outsc: buses.at("busCompressing"),
                outnsc: buses.at("busNotCompressible"), outreverb: buses.at("busReverb"),
                outflanger: buses.at("busFlanger"), outdelay: buses.at("busDelay"),
                compressible: compressible, compressing: compressing,
                sendreverb: sendReverb, senddelay: sendDelay,
                outtrack: buses.at("bus"++id), vol: vol,
            ]};
            var syn;
            if (monophonic_release>0,{
                if (syns.at(id).notNil,{
                    if (syns.at(id).isRunning,{
                        syns.at(id).set("gate_release",monophonic_release);
                        syns.at(id).set("gate_done",1);
                    });
                });
            });
            this.lfoTrig(id);
            syn=Synth.new("trom",this.withLfo(id,args.value,locked),syns.at("reverb"),\addBefore);
            this.addVoice(id,syn,locked);
            if (retrig>0 and: { hit>0.01 },{
                Routine {
                    retrig.do{
                        hit.wait;
                        if (monophonic_release>0,{
                            syn.set("gate_release",monophonic_release);
                            syn.set("gate_done",1);
                        });
                        this.lfoTrig(id);
                        syn=Synth.new("trom",this.withLfo(id,this.withLive(id,args.value,locked),locked),syns.at("reverb"),\addBefore);
                        NodeWatcher.register(syn);
                        this.addVoice(id,syn,locked);
                        if (monophonic_release>0,{
                            syns.put(id,syn);
                        });
                        nons.put(id++note.floor,syn);
                    };
                }.play;
            });
            NodeWatcher.register(syn);
            if (monophonic_release>0,{
                syns.put(id,syn);
            });
            nons.put(id++note.floor,syn);
        });

        // one hit of a percussion voice (bilun, annad, hringir). key: what a hit with mono release above
        // 0 cuts, the track or the track and a kit's slot. make: gives the synth's name and args for a
        // hit, or nil for none (bilun's fault drops one now and then); called again for each retrig hit
        // (x on a note, the hits spread over the note's duration).
        percNote={ arg id,key,note,mono,retrig,duration,locked,make;
            var hit=duration/(retrig+1);
            var start={ arg live;
                var m=make.value, syn=nil;
                if (mono>0,{
                    if (syns.at(key).notNil,{
                        if (syns.at(key).isRunning,{
                            syns.at(key).set("gate_release",mono);
                            syns.at(key).set("gate_done",1);
                        });
                    });
                });
                if (m.notNil,{
                    var args=m[1]++[
                        out: buses.at("busCompressible"), outsc: buses.at("busCompressing"),
                        outnsc: buses.at("busNotCompressible"), outreverb: buses.at("busReverb"),
                        outflanger: buses.at("busFlanger"), outdelay: buses.at("busDelay"),
                        outtrack: buses.at("bus"++id),
                    ];
                    if (live,{ args=this.withLive(id,args,locked); });
                    this.lfoTrig(id);
                    syn=Synth.new(m[0],this.withLfo(id,args,locked),syns.at("reverb"),\addBefore);
                    NodeWatcher.register(syn);
                    this.addVoice(id,syn,locked);
                    if (mono>0,{ syns.put(key,syn); });
                    nons.put(id++note.floor,syn);
                });
            };
            start.value(false);
            if (retrig>0 and: { hit>0.01 },{
                Routine {
                    retrig.do{
                        hit.wait;
                        start.value(true);
                    };
                }.play;
            });
        };

        // bilun (lib/track.lua play_fn[TYPE_BILUN]): track, slot (0: not a kit), note, db, mode 1-6,
        // length and spacing in seconds, shape, sweep, repeat, crush, fault, pan, compressible,
        // compressing, reverb send, delay send, mono release, retrig, duration, vol, the locks.
        // fault: how much a hit differs from the last: its pitch, length, repeats and spacing move at
        // random, a single hit is sometimes doubled, and at high settings a hit is sometimes left out.
        this.addCommand("bilun_note_on","sffffffffffffffffffffs",{ arg msg;
            var id=msg[1].asString;
            var slot=msg[2].asInteger, note=msg[3], db=msg[4], mode=msg[5].asInteger.clip(1,6);
            var length=msg[6], space=msg[7], shape=msg[8], sweep=msg[9], repeat=msg[10].round.clip(1,16);
            var crush=msg[11], fault=msg[12].clip(0,1), pan=msg[13];
            var vol=msg[21];
            var locked=this.lockSet(msg[22]);
            percNote.value(id,id++"_bilun"++slot,note,msg[18],msg[19],msg[20],locked,{
                var tune=1, len=max(0.0005,length), sp=max(0.002,space), rep=repeat, dropped=false;
                if (fault>0,{
                    tune=2**(fault*fault*1.0.rand2*1.5);
                    len=len*(2**(fault*1.0.rand2*1.2));
                    if (1.0.rand<(fault*0.5),{ rep=(rep+(1.0.rand2*fault*4).round).clip(1,16); });
                    if (1.0.rand<(fault*0.35),{ sp=sp*if(0.5.coin,{0.5},{2/3}); });
                    if ((1.0.rand<(fault*0.3)) and: { rep==1 },{ rep=2; sp=min(sp,0.02+0.04.rand); });
                    dropped=1.0.rand<(fault*fault*0.2);
                });
                if (dropped,{ nil },{
                    ["bilun"++mode,[
                        hz: (note.midicps*tune).clip(1,20000), amp: db.dbamp, pan: pan,
                        length: len.clip(0.0005,4), space: sp, repeat: rep,
                        shape: shape, sweep: sweep, crush: crush,
                        bitsbuf: bufs.at("bilun_bits"), databuf: bufs.at("bilun_data"),
                        compressible: msg[14], compressing: msg[15], sendreverb: msg[16], senddelay: msg[17],
                        vol: vol,
                    ]]
                });
            });
        });

        // annad (lib/track.lua play_fn[TYPE_ANNAD]): track, slot (0: not a kit), note, the note
        // before (for the glide), db, glide in seconds, bend, mode 1-3 (skin, liquid, metal), sweep 1-4
        // (liquid's: +4, +7, +12, +24 semitones), spread, morph, harmonic, attack, decay in seconds,
        // fold, cutoff (a note), resonance, filtered 0/1, pan, compressible, compressing, reverb send,
        // delay send, mono release, retrig, duration, vol, the locks
        this.addCommand("annad_note_on","sffffffffffffffffffffffffffs",{ arg msg;
            var id=msg[1].asString;
            var slot=msg[2].asInteger, note=msg[3], from=msg[4], db=msg[5];
            var mode=msg[9].asInteger.clip(1,3), sw=msg[10].asInteger.clip(1,4)-1;
            var locked=this.lockSet(msg[28]);
            percNote.value(id,id++"_annad"++slot,note,msg[24],msg[25],msg[26],locked,{
                ["annad"++if(mode==3,{1},{0}),[
                    hz: note.midicps, fromhz: from.midicps, glide: msg[6], bend: msg[7], amp: db.dbamp,
                    liquid: if(mode==2,{1},{0}), oct: [4/12,7/12,1,2][sw], part: [0.22,0.06,0.12,0.12][sw],
                    spread: msg[11], morph: msg[12], harm: msg[13], att: msg[14], decay: max(0.01,msg[15]),
                    fold: msg[16], cutoff: msg[17], res: msg[18], filtered: msg[19], pan: msg[20],
                    compressible: msg[21], compressing: msg[22], sendreverb: msg[23], senddelay: msg[8],
                    vol: msg[27],
                ]]
            });
        });

        // hringir (lib/track.lua play_fn[TYPE_HRINGIR]): track, note, db, bend, structure,
        // brightness, damping, position, pan, compressible, compressing, reverb send, delay send, mono
        // release, retrig, duration, vol, the locks
        this.addCommand("hringir_note_on","sffffffffffffffffs",{ arg msg;
            var id=msg[1].asString;
            var note=msg[2];
            var locked=this.lockSet(msg[18]);
            percNote.value(id,id++"_hringir",note,msg[14],msg[15],msg[16],locked,{
                ["hringir",[
                    hz: note.midicps, amp: msg[3].dbamp, bend: msg[4], structure: msg[5], brightness: msg[6],
                    damping: msg[7], position: msg[8], pan: msg[9],
                    compressible: msg[10], compressing: msg[11], sendreverb: msg[12], senddelay: msg[13],
                    vol: msg[17],
                ]]
            });
        });

        this.addCommand("oilcan_note_on","fffffffffffffffffffffsffffffs",{ arg msg;
            var freq=msg[1];
            var attack=msg[2];
            var fb=msg[3];
            var sweep_time=msg[4];
            var sweep_ix=msg[5];
            var mod_ratio=msg[6];
            var mod_rel=msg[7];
            var mod_ix=msg[8];
            var car_rel=msg[9]; //this is overall release
            var fold=msg[10];
            var gain=msg[11];
            var routing=msg[12];
            var pan=msg[13];
            var headroom=msg[14];
            // msg[15]: level, unused
            var duration=msg[16];
            var sendCompressible=msg[17];
            var sendCompressing=msg[18];
            var sendReverb=msg[19];
            var lpf=msg[20].midicps;
            var monophonic_release=msg[21];
            var id=msg[22].asString;
            var sendFlanger=msg[23];
            var retrig=msg[24];
            var sendDelay=msg[25];
            var note=msg[26];
            var decimate=msg[27];
            var vol=msg[28];
            var locked=this.lockSet(msg[29]);
            var syn;
     
            if (monophonic_release>0,{
                if (syns.at(id).notNil,{
                    if (syns.at(id).isRunning,{   
                        syns.at(id).set("gate_release",monophonic_release);
                        syns.at(id).set("gate_done",1);
                    });
                });
            });
            this.lfoTrig(id);
            syn=Synth.new("oilcan",this.withLfo(id,[
                freq: freq,
                gain: gain,
                headroom: headroom,
                attack: attack,
                pan: pan,
                fb: fb,
                car_rel: car_rel,
                gate_release: car_rel,
                sweep_time: sweep_time,
                sweep_ix: sweep_ix,
                mod_ratio: mod_ratio,
                mod_rel: mod_rel,
                mod_ix: mod_ix,
                fold: fold,
                routing: routing,
                lpf:lpf,
                decimate: decimate,
                duration: (duration / (retrig + 1)),
                out: buses.at("busCompressible"),
                outsc: buses.at("busCompressing"),
                outnsc: buses.at("busNotCompressible"),
                outreverb: buses.at("busReverb"),outflanger: buses.at("busFlanger"),outdelay: buses.at("busDelay"),
                compressible: sendCompressible,
                compressing: sendCompressing,
                sendreverb: sendReverb,
                senddelay: sendDelay,
                sendflanger: sendFlanger,
                outtrack: buses.at("bus"++id),
                vol: vol,
            ],locked),syns.at("reverb"),\addBefore);
            this.addVoice(id,syn,locked);
            if (retrig>0,{
                if ((duration/ (retrig+1))>0.01, {
                    Routine {
                        (retrig).do{ arg i;
                            (duration/ (retrig+1) ).wait;
                            syn.set("gate_release",monophonic_release+0.05);
                            syn.set("gate_done",1);
                            this.lfoTrig(id);
                            syn=Synth.new("oilcan", this.withLfo(id,this.withLive(id,[
                                freq: freq,
                                gain: gain,
                                headroom: headroom,
                                attack: attack,
                                pan: pan,
                                fb: fb,
                                car_rel: car_rel,
                                gate_release: car_rel,
                                sweep_time: sweep_time,
                                sweep_ix: sweep_ix,
                                mod_ratio: mod_ratio,
                                mod_rel: mod_rel,
                                mod_ix: mod_ix,
                                fold: fold,
                                routing: routing,
                                lpf: lpf,
                                decimate: decimate,
                                duration: (duration / (retrig + 1)),
                                out: buses.at("busCompressible"),
                                outsc: buses.at("busCompressing"),
                                outnsc: buses.at("busNotCompressible"),
                                outreverb: buses.at("busReverb"),outflanger: buses.at("busFlanger"),outdelay: buses.at("busDelay"),
                                compressible: sendCompressible,
                                compressing: sendCompressing,
                                sendreverb: sendReverb,
                                senddelay: sendDelay,
                                sendflanger: sendFlanger,
                                outtrack: buses.at("bus"++id),
                                vol: vol,
                            ],locked),locked), syns.at("reverb"), \addBefore);
                            this.addVoice(id,syn,locked);
                        };
                    }.play;
                });
            });
            NodeWatcher.register(syn);
            if (monophonic_release>0,{
                syns.put(id,syn);
            });
            nons.put(id++note.floor,syn); 
        }); 

        this.addCommand("load_buffer","s",{ arg msg;
            var id=msg[1];
            Buffer.read(context.server, id, action: {arg buf;
                this.dbg("loaded"+id);
                bufs.put(id,buf);
            });
        });

        // normalize (lib/sample.lua Sample:normalize): the sample's peak, its largest absolute value,
        // sent back as "peak" with the instrument number
        this.addCommand("sample_peak","is",{ arg msg;
            var id=msg[1], filename=msg[2];
            var measure={ arg buf;
                buf.loadToFloatArray(action:{ arg a;
                    NetAddr("127.0.0.1",10111).sendMsg("peak",id,a.as(Signal).peak);
                });
            };
            if (bufs.at(filename).notNil,{
                measure.value(bufs.at(filename));
            },{
                Buffer.read(context.server,filename,action:{ arg buf;
                    bufs.put(filename,buf);
                    measure.value(buf);
                });
            });
        });

        // the metronome's click (lib/recorder.lua): amp, accent (1 on the bar's first beat)
        this.addCommand("metro_click","ff",{ arg msg;
            Synth.new(\metroClick,[\amp,msg[1],\accent,msg[2]],nil,\addToTail);
        });

        // stop all (CTRL+SHIFT+ENTER): every sounding note of every track fades out over 20 ms
        // (kill, as voice stealing does), long samples too, and the file picker's preview
        this.addCommand("stop_all","", { arg msg;
            voices.keysValuesDo({ arg id,list;
                // freed voices leave the list (addVoice: onFree); one just started may not be
                // "running" yet, so no isRunning check
                list.copy.do({ arg syn;
                    if (extSyns.includes(syn).not,{ syn.set(\kill,1) }); // external inputs keep running
                });
            });
            if (syns.at("audition").notNil,{
                if (syns.at("audition").isRunning,{
                    syns.at("audition").set(\t_free,1);
                });
            });
        });

        // a track was stopped: its sounding samples (slices, melodic notes) fade out over their release
        this.addCommand("track_release","s", { arg msg;
            var list=voices.at(msg[1].asString);
            if (list.notNil,{
                list.copy.do({ arg syn;
                    if (extSyns.includes(syn).not,{ syn.set(\gate,0) });
                });
            });
        });

        this.addCommand("audition_off","", { arg msg;
            if (syns.at("audition").notNil,{
                if (syns.at("audition").isRunning,{
                    syns.at("audition").set(\t_free,1);
                });
            });
        });


        this.addCommand("audition_on","s", { arg msg;
            var server=context.server;
            var dontLoad=false;
            if (bufs.at("audition").notNil,{
                dontLoad=bufs.at("audition").path==msg[1];
                if (syns.at("audition").notNil,{
                    if (syns.at("audition").isRunning,{
                        syns.at("audition").set(\t_free,1);
                    });
                });
            });
            if (dontLoad==true,{
                syns.put("audition",Synth.head(server,"playerOneShot"++bufs.at("audition").numChannels,[\bufnum,bufs.at("audition"),\sampleStart,0,\sampleEnd,bufs.at("audition").duration,\xfade,0,\watch,15]));
                NodeWatcher.register(syns.at("audition"));
            },{
                Buffer.read(server,msg[1],action:{ arg buf;
                    this.dbg("loaded "++msg[1]++"into buf "++buf.bufnum);
                    bufs.put("audition",buf);
                    syns.put("audition",Synth.head(server,"playerOneShot"++bufs.at("audition").numChannels,[\bufnum,bufs.at("audition"),\sampleStart,0,\sampleEnd,bufs.at("audition").duration,\xfade,0,\watch,15]));
                    NodeWatcher.register(syns.at("audition"));
                });
            });
        });

        // a take of one track (lib/recorder.lua). rec_track_start: track, gain, mono (0/1).
        // rec_track_gain: the level, while it runs. rec_track_stop: path, seconds: the take so far is
        // written there (24 bit; "" or 0 s: thrown away).
        this.addCommand("rec_track_start","sff", { arg msg;
            var id=msg[1].asString;
            if (syns.at("rectrack").notNil,{
                if (syns.at("rectrack").isRunning,{ syns.at("rectrack").free; });
            });
            if (buses.at("bus"++id).notNil,{
                syns.put("rectrack", Synth.new("rectrack", [
                    bus: buses.at("bus"++id), buf: bufs.at("rectrack"), gain: msg[2], mono: msg[3],
                ], syns.at("reverb"), \addAfter));
                NodeWatcher.register(syns.at("rectrack"));
            });
        });

        this.addCommand("rec_track_gain","f", { arg msg;
            if (syns.at("rectrack").notNil,{
                if (syns.at("rectrack").isRunning,{ syns.at("rectrack").set(\gain,msg[1]); });
            });
        });

        this.addCommand("rec_track_stop","sf", { arg msg;
            var path=msg[1].asString;
            var frames=(msg[2]*context.server.sampleRate).asInteger.min(bufs.at("rectrack").numFrames);
            if (syns.at("rectrack").notNil,{
                if (syns.at("rectrack").isRunning,{ syns.at("rectrack").free; });
                syns.removeAt("rectrack");
            });
            if ((path.size>0) and: { frames>0 },{
                bufs.at("rectrack").write(path,"wav","int24",frames,0);
            });
        });

        this.addCommand("mixer","f", { arg msg;
            if (msg[1]>0,{
                syns.put("mixer", Synth.new("mixer", [
                    bus1: buses.at("bus1"),
                    bus2: buses.at("bus2"),
                    bus3: buses.at("bus3"),
                    bus4: buses.at("bus4"),
                    bus5: buses.at("bus5"),
                    bus6: buses.at("bus6"),
                    bus7: buses.at("bus7"),
                    bus8: buses.at("bus8"),
                    bus9: buses.at("bus9"),
                    bus10: buses.at("bus10"),
                ], syns.at("reverb"), \addAfter));
                NodeWatcher.register(syns.at("mixer"));
            }, {
                if (syns.at("mixer").notNil,{
                    if (syns.at("mixer").isRunning,{
                        syns.at("mixer").free;
                    });
                })
            })
        });

        this.addCommand("mx","sffffffffffffsfs", { arg msg;
            var folder=msg[1].asString;
            var note=msg[2];
            var velocity=msg[3];
            var amp=msg[4];
            var pan=msg[5];
            var attack=msg[6];
            var release=msg[7];
            var duration=msg[8];
            var sendCompressible=msg[9];
            var sendCompressing=msg[10];
            var sendReverb=msg[11];
            var sendFlanger=msg[12];
            var sendDelay=msg[13];
            var track=msg[14].asString;
            var vol=msg[15];
            var locked=this.lockSet(msg[16]);
            this.lfoTrig(track);
            mx.note(folder,note,velocity,amp,pan,attack,release,duration,sendCompressible,sendCompressing,sendReverb,sendFlanger,sendDelay,
                this.withLfo(track,[\outtrack,buses.at("bus"++track),\vol,vol],locked),
                { arg node; this.addVoice(track,node,locked); });
        });

        this.addCommand("mx_synths","sffffffffffffffffsffffffffs", { arg msg;
            var synth=msg[1].asString;
            var note=msg[2];
            var db=msg[3];
            var sub=msg[4];
            var pan=msg[5];
            var attack=msg[6];
            var release=msg[7];
            var mod1=msg[8];
            var mod2=msg[9];
            var mod3=msg[10];
            var mod4=msg[11];
            var duration=msg[12];
            var sendCompressible=msg[13];
            var sendCompressing=msg[14];
            var sendReverb=msg[15];
            var lpf=msg[16].midicps;
            var monophonic_release=msg[17];
            var id=msg[18];
            var sendFlanger=msg[19];
            var retrig=msg[20];
            var db_add=msg[21];
            var sendDelay=msg[22];
            var lastnote=msg[23];
            var glide=msg[24];
            var bend=msg[25];
            var vol=msg[26];
            var locked=this.lockSet(msg[27]);
            var syn;
            var makeup=mxMakeup.at(synth.asSymbol) ? 0;
            if (monophonic_release>0,{
                if (syns.at(id).notNil,{
                    if (syns.at(id).isRunning,{
                        syns.at(id).set("gate_release",monophonic_release);
                        syns.at(id).set("gate_done",1);
                    });
                });
            });
            this.lfoTrig(id);
            syn=Synth.new(synth,this.withLfo(id,[
                hz: note.midicps,
                lasthz: lastnote.midicps,
                amp: (db+db_add+makeup).dbamp,
                sub: (sub+db_add).dbamp,
                pan: pan,
                attack: attack,
                release: release,
                gate_release: release,
                glide: glide,
                bend: bend,
                mod1: mod1,
                mod2: mod2,
                mod3: mod3,
                mod4: mod4,
                duration: (duration / (retrig + 1)),
                out: buses.at("busCompressible"),
                outsc: buses.at("busCompressing"),
                outnsc: buses.at("busNotCompressible"),
                outreverb: buses.at("busReverb"),outflanger: buses.at("busFlanger"),outdelay: buses.at("busDelay"),
                compressible: sendCompressible,
                compressing: sendCompressing,
                sendreverb: sendReverb,
                senddelay: sendDelay,
                lpf: lpf,
                sendflanger: sendFlanger,
                outtrack: buses.at("bus"++id),
                vol: vol,
            ],locked),syns.at("reverb"),\addBefore);
            this.addVoice(id,syn,locked);
            if (retrig>0,{
                if ((duration/ (retrig+1))>0.01, {
                    Routine {
                        (retrig).do{ arg i;
                            (duration/ (retrig+1) ).wait;
                            syn.set("gate_release",monophonic_release+0.05);
                            syn.set("gate_done",1);
                            this.lfoTrig(id);
                            syn=Synth.new(synth, this.withLfo(id,this.withLive(id,[
                                hz: note.midicps,
                                lasthz: lastnote.midicps,
                                amp: (db+(db_add*(i+1))+makeup).dbamp,
                                sub: (sub+(db_add*(i+1))).dbamp,
                                pan: pan,
                                attack: attack,
                                release: release,
                                gate_release: release,
                                glide: glide,
                bend: bend,
                                mod1: mod1,
                                mod2: mod2,
                                mod3: mod3,
                                mod4: mod4,
                                duration: (duration / (retrig + 1)),
                                out: buses.at("busCompressible"),
                                outsc: buses.at("busCompressing"),
                                outnsc: buses.at("busNotCompressible"),
                                outreverb: buses.at("busReverb"),outflanger: buses.at("busFlanger"),outdelay: buses.at("busDelay"),
                                compressible: sendCompressible,
                                compressing: sendCompressing,
                                sendreverb: sendReverb,
                                senddelay: sendDelay,
                                lpf: lpf,
                                sendflanger: sendFlanger,
                                outtrack: buses.at("bus"++id),
                                vol: vol,
                            ],locked),locked), syns.at("reverb"), \addBefore);
                            this.addVoice(id,syn,locked);
                        };
                    }.play;
                });
            });
            NodeWatcher.register(syn);
            if (monophonic_release>0,{
                syns.put(id,syn);
            });
            nons.put(id++note.floor,syn);
        });



        this.addCommand("note_off","sf", { arg msg;
            var key=msg[1]++(msg[2].asFloat.floor);
            // ["mx_synths_note_off",key].postln;
            if (nons.at(key).notNil,{
              //   ["mx_synths_note_off",key,"notNil"].postln;
                if (nons.at(key).isRunning,{
                  //  ["mx_synths_note_off",key,"notNil","isRunning"].postln;
                    nons.at(key).set("gate_done",1);
                });
            });
        });

        // ^ zyxdrasil specific


        this.addCommand("reverb","f", { arg msg;
            this.reverbOn(msg[1]);
        });

        this.addCommand("flanger","f", { arg msg;
            this.flangerOn(msg[1]);
        });

        this.addCommand("flanger_set","sf",{ arg msg;
            if (syns.at("flanger").notNil,{
                syns.at("flanger").set(msg[1].asSymbol,msg[2]);
            });
        });
    }

    free {
        // zyxdrasil Specific v0.0.1
        bufs.keysValuesDo({ arg buf, val;
            val.free;
        });
        syns.keysValuesDo({ arg buf, val;
            val.free;
        });
        buses.keysValuesDo({ arg buf, val;
            val.free;
        });
        oscs.keysValuesDo({ arg buf, val;
            val.free;
        });
        bufsDelay.do(_.free);
        if (lfoGroup.notNil,{ lfoGroup.free; });
        lfoBus.do({ arg bs; bs.do(_.free); });
        // ^ zyxdrasil specific
    }
}
