# godot-fantasy-map-bridge
An app to visualize in Godot 3D engine cities created by watabou's medieval fantasy city generator, integrated with Azgaar's Fantasy Map Generator.

This is an work in progress, and at this moment it is in active development and not yet ready to be released. It is being refactored, and should contain bugs. Also several features are still missing or being implemented. Use the code at your own risk.

It uses several aspects of Geographic Information Systems, mainly in SQL without the use of any specialized apps, to solve things that are used in the procedural generation, such as "which blocks are close to the castle?". Also it reads the data exported from Watabou's in GeoJSON format.

[Godot 3D Engine](https://godotengine.org/)

[Azgaar's Fantasy Map Generator](https://azgaar.github.io/Fantasy-Map-Generator/)

[Watabou's medieval fantasy city generator](https://watabou.github.io/city-generator)

## Geographic Information System Aspects

For instance, one of the spatial queries used is the following. It's purpose is to dectect when towers overlap roads, because in such cases we will need to add a gate. LEAD is used to get the next vertex to calculate distances. Manhattan distances (L1 distances) are used to get a better performance, but also because the SQLite extension in Godot didn't include square root :D 

```
WITH towers AS
(   SELECT  h.id as h_id, vxs.house_id, x as tx, z as tz,
            vxs.id as h_vx_id,
            COALESCE( CAST( content as NUMERIC ), 8.0 ) as tower_r
      FROM
            houses h
     INNER  JOIN
            house_vxs vxs
        ON  vxs.house_id = h.id
       AND  h.burg_seed = {seed}
       AND  notes LIKE '% tower %'
      LEFT  JOIN
            burg_info i
        ON  i.seed = ( SELECT content FROM burg_info WHERE id = {seed})
       AND  title = 'towerRadius'
),
vxs AS
(   SELECT  r.id as r_id, vxs.road_id, x, z,
            vxs.id as r_vx_id, 
            LEAD( vxs.x ) OVER (PARTITION BY vxs.road_id ORDER BY vxs.id ) as nxt_x,
            LEAD( vxs.z ) OVER (PARTITION BY vxs.road_id ORDER BY vxs.id ) as nxt_z
      FROM
            roads r
     INNER  JOIN
            road_vxs vxs
        ON  vxs.road_id = r.id
       AND  r.burg_seed = {seed}
),
overlap AS
(   SELECT  h_id as tower_id, road_id, r_vx_id, x, z, nxt_x, nxt_z,
            ABS( nxt_x - x ) / 2 as manh_r_x,
            ABS( nxt_z - z ) / 2 as manh_r_z,
            ABS((( x + nxt_x ) / 2 ) - tx ) as manh_d_x, 
            ABS((( z + nxt_z ) / 2 ) - tz ) as manh_d_z
      FROM  vxs
     CROSS  JOIN
            towers
     WHERE
            nxt_x IS NOT NULL
       AND  ( manh_d_x - manh_r_x - tower_r ) < 0
       AND  ( manh_d_z - manh_r_z - tower_r ) < 0
)
SELECT  DISTINCT  tower_id, road_id FROM overlap ORDER BY tower_id, road_id
```
