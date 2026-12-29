# How Well Bots Of The Highest Level Have To Take The Creeps Of A Lane, Which "Play-Gold-Standard.ps1" Measures
@{
    Map   = 'caldavar'

    # Where Two Bots Meet Who Are Alone In Their Teams
    Lane  = 'middle'

    # The Percentage Of All Creeps Dying On The Lane In The First Ten Minutes That The Two Bots Have To Last Hit Or Deny Between Them
    Mark  = 95

    # Every Two Of The Heroes Play Against Each Other, In One Match After Another, And Each Pair Swaps Sides After Every Match
    Pairs = @(
        @('BrainGlaciusBot@5', 'BrainMagmusBot@5'),
        @('BrainGlaciusBot@5', 'BrainFlintBeastwoodBot@5'),
        @('BrainMagmusBot@5', 'BrainFlintBeastwoodBot@5'),
        @('BrainMagmusBot@5', 'BrainWitchSlayerBot@5'),
        @('BrainFlintBeastwoodBot@5', 'BrainWitchSlayerBot@5'),
        @('BrainFlintBeastwoodBot@5', 'BrainPredatorBot@5'),
        @('BrainWitchSlayerBot@5', 'BrainPredatorBot@5'),
        @('BrainWitchSlayerBot@5', 'BrainGlaciusBot@5'),
        @('BrainPredatorBot@5', 'BrainGlaciusBot@5'),
        @('BrainPredatorBot@5', 'BrainMagmusBot@5')
    )
}
