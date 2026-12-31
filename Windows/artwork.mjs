// Same 840 x 752 artboard and occlusion order as the native Shiba rig.
import { ShibaHead, stroke } from './head.mjs';
import { WorkingPose } from './body.mjs';

function tail(ctx, torso, angle) {
  ctx.save();
  const base = ctx.getTransform();
  ctx.translate(596, 507);
  ctx.rotate(angle);
  ctx.translate(-596, -507);
  const mask = new Path2D();
  mask.moveTo(606, 371);
  mask.bezierCurveTo(582, 378, 570, 407, 573, 442);
  stroke(ctx, mask, '#FFF9F2', 7);
  for (const p of [[566,492],[645,546],[746,546],[746,340],[606,340]]) mask.lineTo(...p);
  mask.closePath();
  ctx.clip(mask);
  ctx.drawImage(torso, 0, 0);

  const curl = new Path2D();
  curl.moveTo(575, 442);
  curl.bezierCurveTo(578,420,595,406,615,406);
  curl.bezierCurveTo(645,406,667,429,667,457);
  curl.bezierCurveTo(667,489,646,514,618,523);
  curl.lineTo(574,510);
  curl.closePath();
  ctx.clip(curl);
  ctx.setTransform(base);
  WorkingPose.drawKneeShadow(ctx);
  ctx.restore();
}

function props(ctx, image, opacity, offset = {x:0,y:0}, pressure = 0) {
  const moved = Math.hypot(offset.x, offset.y) > 0.35 || pressure > 0.08;
  ctx.save();
  const mask = new Path2D();
  mask.rect(0, 0, 840, 752);
  if (moved) mask.rect(24, 610, 135, 108);
  if (opacity < 1) mask.rect(92, 480, 84, 80);
  ctx.clip(mask, 'evenodd');
  ctx.drawImage(image, 0, 0);
  ctx.restore();
  if (opacity > 0 && opacity < 1) {
    ctx.save();
    ctx.globalAlpha *= opacity;
    ctx.drawImage(image, 92,480,84,80, 92,480,84,80);
    ctx.restore();
  }
  if (moved) {
    const {x} = offset, y = offset.y + 2.2 * pressure;
    const cord = new Path2D();
    cord.moveTo(64,718);
    cord.bezierCurveTo(76,712,81 + 0.75*x,701+y,85+x,690+y);
    stroke(ctx,cord,'rgba(110,110,102,0.85)',2.1);
    ctx.drawImage(image,59,616,86,77,59+x,616+y,86,77);
  }
}

export function drawDog(ctx, assets, { motion, lights }, opacity = 1) {
  ctx.save();
  const pose = new WorkingPose(ctx, motion);
  const head = new ShibaHead(motion);
  head.rim(ctx);
  pose.rim();
  tail(ctx, assets.torso, motion.tailAngle);
  pose.chest();
  props(ctx, assets.props, opacity, motion.mouseOffset, motion.mousePressure);
  ctx.drawImage(assets.deck, 0, 0);
  for (const { corners, intensity } of lights) {
    if (intensity <= 0.005) continue;
    ctx.save();
    ctx.globalAlpha *= intensity;
    ctx.beginPath();
    for (const p of corners) ctx.lineTo(p.x,p.y);
    ctx.closePath();
    ctx.fillStyle = '#ffb513';
    ctx.fill();
    const rim = new Path2D();
    rim.moveTo(corners[2].x,corners[2].y);
    rim.lineTo(corners[3].x,corners[3].y);
    stroke(ctx,rim,'#e6660a',3.5);
    ctx.restore();
  }
  pose.paws();
  head.draw(ctx);
  ctx.restore();
}

export function drawPaper(ctx, assets, frame) {
  const {sheet,sx,sy,sw,sh,dx,dy,dw,dh} = frame;
  props(ctx, assets.props, 0);
  ctx.drawImage(assets.deck, 0, 0);
  ctx.drawImage(assets.sheets[sheet], sx, sy, sw, sh, dx, dy, dw, dh);
}
