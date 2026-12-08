/* The room: twenty tables of nine, numbered from the front (tables 1 to 4 beside the high table, left to right, and
   17 to 20 by the entrance), with the family table (5) ringed in gold. Drawn by the overall view and the host pages */
(function(){
  'use strict';
  var COLS=[62,154,246,338],ROWS={1:110,2:222,3:334,4:446,5:558};   /* rows 112 apart: room for a three-line name under a table */
  function pos(t){var r=Math.ceil(t/4),c=(t-1)%4;return {x:COLS[c],y:ROWS[r]};}
  function esc(t){return String(t).replace(/[&<>"]/g,function(c){return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c];});}
  /* o.chairs(t): the chairs at table t; o.paint(chair): {fill,stroke,dashed,width}; o.label(t): the line under the table;
     o.aria(t): what a screen reader hears for the table;
     o.special(t): true for the table set aside, drawn as an oval with the word Reserved where its number would be */
  function svg(o){
    var out='<rect x="110" y="18" width="180" height="30" rx="4" fill="#fffaf2" stroke="#c9a45e" stroke-width="1"/>'+
      '<text x="200" y="37" text-anchor="middle" font-size="12" font-weight="600" fill="#4c2f25">High table</text>';
    for(var t=1;t<=20;t++){
      var p=pos(t);
      out+='<g class="tbl" tabindex="0" role="button" aria-label="'+esc(o.aria(t))+'" data-t="'+t+'">';
      var sp=!!(o.special&&o.special(t)),rx=sp?42:31;   /* the table set aside: an oval wide enough for the word, chairs around it */
      out+=sp?'<ellipse class="t" cx="'+p.x+'" cy="'+p.y+'" rx="31" ry="20" fill="#fffaf2" stroke="#c9b48f" stroke-width="1"/>':
        '<circle class="t" cx="'+p.x+'" cy="'+p.y+'" r="20" fill="#fffaf2" stroke="#c9b48f" stroke-width="1"/>';
      if(t===5)out+='<circle cx="'+p.x+'" cy="'+p.y+'" r="24" fill="none" stroke="#c9a45e" stroke-width="1"/>';
      out+=sp?'<text x="'+p.x+'" y="'+(p.y+4)+'" text-anchor="middle" font-size="11.5" font-weight="600" fill="#4c2f25">Reserved</text>':
        '<text x="'+p.x+'" y="'+(p.y+5)+'" text-anchor="middle" font-size="14" font-weight="600" fill="#4c2f25">'+t+'</text>';
      o.chairs(t).forEach(function(s,k){
        var a=(-90+40*k)*Math.PI/180,cx=p.x+rx*Math.cos(a),cy=p.y+31*Math.sin(a),c=o.paint(s);
        out+='<circle cx="'+cx.toFixed(1)+'" cy="'+cy.toFixed(1)+'" r="4.6" fill="'+c.fill+'" stroke="'+c.stroke+'" stroke-width="'+(c.width||1)+'"'+(c.dashed?' stroke-dasharray="2 1.6"':'')+'/>';
      });
      var lab=String(o.label(t)).split('\n');   /* a long name comes in two lines */
      out+='<text x="'+p.x+'" y="'+(p.y+50)+'" text-anchor="middle" font-size="10.5" fill="#7c6a5f">'+lab.map(function(s,i){return '<tspan x="'+p.x+'"'+(i?' dy="11"':'')+'>'+esc(s)+'</tspan>';}).join('')+'</text></g>';
    }
    return out+'<text x="200" y="648" text-anchor="middle" font-size="11" font-weight="600" letter-spacing="2" fill="#7c6a5f">ENTRANCE</text>';
  }
  /* tap or Enter on a table */
  function onTable(el,fn){
    el.addEventListener('click',function(e){var g=e.target.closest('.tbl');if(g)fn(+g.getAttribute('data-t'));});
    el.addEventListener('keydown',function(e){var g=e.target.closest('.tbl');if(g&&(e.key==='Enter'||e.key===' ')){e.preventDefault();fn(+g.getAttribute('data-t'));}});
  }
  window.ROOM={svg:svg,pos:pos,onTable:onTable};
})();
