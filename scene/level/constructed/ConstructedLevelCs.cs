using Godot;

[GlobalClass]
public partial class ConstructedLevelCs : BaseLevelCs
{
	public override void _Ready()
	{		
		base._Ready();
		GD.Print(">>> ConstructedLevelCs --> Hello from C#");
	}
}
