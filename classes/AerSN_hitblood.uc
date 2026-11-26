class AerSN_hitblood extends SpawnNotify;

simulated event Actor SpawnNotification(Actor A){
   a.destroy();
//   if(a.isa('HumanCarcass')) return A;          // skip player corpses
   return none;
}

defaultproperties{
   ActorClass=Class'UnrealShare.BloodPuff'
   bHidden=True
}
