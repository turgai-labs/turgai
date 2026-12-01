import DistributedCluster
import TurgaiCalls

extension DistributedReception.Key where Guest == DiscoverableObject {
    /// Where the virtual actors offered in `space` check in, found there by the name their id gives
    /// them: no other space finds them.
    public static func virtualObjects(in space: SpaceAddress) -> Self {
        Self(id: "turgai.objects.virtual/\(space.name)")
    }
}
