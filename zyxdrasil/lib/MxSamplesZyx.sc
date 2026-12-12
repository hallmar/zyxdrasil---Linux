MxSamplesZyx {

	classvar <>debug=false; // the engine's debug switch: print what happens per note

	var server;
	var maxSamples;

	var <ins;

	var busCompressible;
	var busNotCompressible;
	var busCompressing;
	var busReverb;
	var busFlanger;
	var busDelay;

	var garbageCollector;

	*new {
		arg serverName,numberMaxSamples,argBusCompressible,argBusNotCompressible,argBusCompressing,argBusReverb,argBusFlanger,argBusDelay;
		^super.new.init(serverName,numberMaxSamples,argBusCompressible,argBusNotCompressible,argBusCompressing,argBusReverb,argBusFlanger,argBusDelay);
	}

	init {
		arg serverName,numberMaxSamples,argBusCompressible,argBusNotCompressible,argBusCompressing,argBusReverb,argBusFlanger,argBusDelay;
		server=serverName;
		maxSamples=numberMaxSamples;
		busCompressible=argBusCompressible;
		busNotCompressible=argBusNotCompressible;
		busCompressing=argBusCompressing;
		busReverb=argBusReverb;
		busFlanger=argBusFlanger;
		busDelay=argBusDelay;

		ins=Dictionary.new();

		// unload old buffers periodically
		garbageCollector=Routine {
			loop {
				var diskMB=0.0;
				ins.keysValuesDo({arg k1, val;
					val.buf.keysValuesDo({arg k,v;
						diskMB=diskMB+(v.numFrames*v.numChannels*4.0/1000000.0);
					});
				});
				if (diskMB>100.0,{
					if (debug,{ ("current mb usage: "++diskMB).postln; });
					ins.keysValuesDo({arg k, val;
						val.garbageCollect;
					});	
					1.wait;
				},{
					3.wait;
				});
			}
		}.play;
	}

	note {
		arg folder,note,velocity,amp,pan,attack,release,duration,sendCompressible,sendCompressing,sendReverb,sendFlanger,sendDelay,extraArgs,onVoice;
		if (ins.at(folder).isNil,{
			ins.put(folder,MxSamplesZyxclades(server,folder,maxSamples,busCompressible,busNotCompressible,busCompressing,busReverb,busFlanger,busDelay));
		});
		ins.at(folder).noteOn(note,velocity,amp,pan,attack,release,duration,sendCompressible,sendCompressing,sendReverb,sendFlanger,sendDelay,extraArgs,onVoice);
	}

	free {
		garbageCollector.stop;
		ins.keysValuesDo({ arg note, val;
			val.free;
		});
		ins.free;
	}

}
