using Godot;

[GlobalClass]
public partial class DarkLevelCs : BaseLevelCs
{
	public override void _Ready()
	{
		base._Ready();
		GD.Print(">>> DarkLevelCs --> Hello from C#");
	}
}
