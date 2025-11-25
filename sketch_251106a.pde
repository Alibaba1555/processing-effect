/*
 * Nebula Blue version — 星云冷蓝版（全屏 + 自适应粒子数量 + 自主漂移 + 呼吸 + 连线）
 * - 冷蓝主色，带一点紫色偏移，像星云气体
 * - 使用 ADD 混合叠加发光
 * - 速度越快越亮，碰撞局部闪亮
 * - 粒子有柔和大光晕，叠加出云雾感
 * - 近距离粒子之间有淡淡的丝状连线（星云纤维）
 */

int MAX_PARTICLES;            // 运行时根据屏幕计算
ArrayList<Particle_c> particles;
float globalPulse = 1.0;

void setup() {
  // 全屏显示（使用 P2D 提升性能）
  fullScreen(P2D);
  smooth(4);
  colorMode(HSB, 360, 100, 100, 100);

  // 根据屏幕分辨率自适应粒子数量
  // 大概密度：每像素 0.00045 个粒子，并限制在 400–2000 之间
  float countF = displayWidth * displayHeight * 0.00045;
  MAX_PARTICLES = int(constrain(countF, 400, 2000));

  particles = new ArrayList<Particle_c>();
  for (int i = 0; i < MAX_PARTICLES; i++) {
    particles.add(new Particle_c(i));
  }
}

void draw() {
  // 全局呼吸节奏（0.9 ~ 1.1 之间缓慢变化）
  float t = frameCount * 0.02;
  globalPulse = 0.9 + 0.2 * (sin(t) * 0.5 + 0.5);

  // 先用正常 BLEND 清淡背景，保留拖尾
  blendMode(BLEND);
  noStroke();
  fill(0, 0, 0, 18);  // 越小拖尾越长，云雾越厚
  rect(0, 0, width, height);

  // 粒子与发光用 ADD 混合，叠加出星云感
  blendMode(ADD);

  for (Particle_c p : particles) {
    p.update();
  }
  drawConnections();

  // 可选：回到 BLEND，避免之后画 UI 也被 ADD 影响
  // blendMode(BLEND);
}

// 星云丝状连线
void drawConnections() {
  // 只检查相邻的少数几个，避免太卡
  float maxDist = 120;   // 连线最大距离（略拉长一点，像细丝）
  int neighborSpan = 6;  // 每个粒子只看后面 6 个

  strokeWeight(1.2);

  for (int i = 0; i < particles.size(); i++) {
    Particle_c a = particles.get(i);
    for (int j = i + 1; j < min(i + neighborSpan, particles.size()); j++) {
      Particle_c b = particles.get(j);
      float d = dist(a.position.x, a.position.y, b.position.x, b.position.y);
      if (d < maxDist) {
        float alpha = map(d, 0, maxDist, 18, 0); // 越近越亮但整体很柔
        // 使用两者的平均色相，做淡淡的蓝紫丝线
        float hueMid = (a.baseHue + b.baseHue) * 0.5;
        stroke(hueMid, 15, 90, alpha);
        line(a.position.x, a.position.y, b.position.x, b.position.y);
      }
    }
  }
}


// ---------------------------------------------
// 粒子类：带色相偏移 + 自主漂移 + 碰撞 + 发光
// ---------------------------------------------

class Particle_c {
  PVector position;
  PVector velocity;
  PVector prev;
  int id;
  float r, m;

  float p_collision;  
  float t_collision;  
  float flash;
  float trailAlpha;

  // 颜色相关：每个粒子一个基础色相 & 轻微偏移
  float baseHue;

  // 用于噪声驱动（Perlin noise 风场）
  float noiseOffsetX;
  float noiseOffsetY;

  Particle_c(int _id) {
    position = new PVector(random(0, width), random(0, height));

    // 初始给一点点随机速度，让一开始就有轻微漂移
    velocity = PVector.random2D();
    velocity.mult(random(0.08, 0.3));
    prev = position.copy();

    r = random(1.5, 4.0);    // 稍微大一点，光晕更像云团
    m = r * 0.1;
    id = _id;

    p_collision = 0.1;
    t_collision = millis();
    flash = 0;
    trailAlpha = random(14, 26);

    // 冷蓝星云色相：略微从青蓝到蓝紫区间
    baseHue = random(195, 255);

    noiseOffsetX = random(1000);
    noiseOffsetY = random(1000);
  }

  void update() {
    prev.set(position);

    // 自主缓慢漂移（噪声风场为主，jitter 辅助）
    selfDrift();

    checkCollisionWithOthers();
    checkBoundaryCollision();
    checkAgainstMouse();
    applyFriction();
    position.add(velocity);
    flash *= 0.90;
    display();
  }

  // 让粒子自己慢慢动：更偏流体 / 星云感
  void selfDrift() {
    // 轻微随机 jitter，避免轨迹太规整
    float driftStrength = 0.004;
    PVector jitter = PVector.random2D();
    jitter.mult(driftStrength);
    velocity.add(jitter);

    // Perlin 噪声风场：大尺度柔和流动
    float noiseScale = 0.0015;
    float angle = noise(position.x * noiseScale + noiseOffsetX,
                        position.y * noiseScale + noiseOffsetY) * TWO_PI * 2.0;
    PVector wind = new PVector(cos(angle), sin(angle));
    wind.mult(0.015); // 噪声风的强度，控制星云流动速度
    velocity.add(wind);

    // 轻微推进噪声偏移，让风场缓慢变化
    noiseOffsetX += 0.0006;
    noiseOffsetY += 0.0006;
  }

  void checkAgainstMouse() {
  if (mousePressed) {
    PVector mVect = new PVector(mouseX, mouseY);
    float d = PVector.dist(position, mVect);

    if (d < 250) {   // 半径从 110 → 250, 影响范围大很多
      float theta = atan2(position.y - mVect.y, position.x - mVect.x);

      // ★ 旋涡效果（更像星云被搅动）
      float swirl = (250 - d) * 0.0008;
      velocity.x += -sin(theta) * swirl;
      velocity.y +=  cos(theta) * swirl;

      // ★ 推开效果（鼠标像爆炸源）
      float force = (250 - d) * 0.0016;  // 0.0009 → 0.0016，增强一倍
      velocity.x += cos(theta) * force;
      velocity.y += sin(theta) * force;
    }
  }
}


  void applyFriction() {
    // 稍微降低摩擦，让漂移更持久
    velocity.mult(0.994);

    // 限制最大速度，防止粒子飞得太快
    float maxSpeed = 3.5;
    float spd = velocity.mag();
    if (spd > maxSpeed) {
      velocity.setMag(maxSpeed);
    }
  }

  void checkCollisionWithOthers() {
    if (random(0, 1) > p_collision) return;
    boolean collision = false;
    for (int i = 0; i < particles.size(); i++) {
      if (i != id) {
        Particle_c p = particles.get(i);
        if (checkCollision(p)) collision = true;
      }
    }
    if (collision) {
      t_collision = millis();
      p_collision += 0.3;
      if (p_collision > 1) p_collision = 1.0;
    } else {
      if (millis() - t_collision > (1000 / frameRate)) {
        t_collision = millis();
        p_collision -= 0.1;
        if (p_collision < 0.3) p_collision = 0.3;
      }
    }
  }

  void checkBoundaryCollision() {
    if (position.x > width - r) {
      position.x = width - r;
      velocity.x *= -1;
    } else if (position.x < r) {
      position.x = r;
      velocity.x *= -1;
    } else if (position.y > height - r) {
      position.y = height - r;
      velocity.y *= -1;
    } else if (position.y < r) {
      position.y = r;
      velocity.y *= -1;
    }
  }

  boolean checkCollision(Particle_c other) {
    boolean collision = false;
    PVector bVect = PVector.sub(other.position, position);
    float bVectMag = bVect.mag();

    if (bVectMag < r + other.r) {
      collision = true;
      float theta = atan2(other.position.y - position.y, other.position.x - position.x);
      float sine = sin(theta);
      float cosine = cos(theta);

      PVector[] bTemp = { new PVector(), new PVector() };
      bTemp[1].x = cosine * bVect.x + sine * bVect.y;
      bTemp[1].y = cosine * bVect.y - sine * bVect.x;

      PVector[] vTemp = { new PVector(), new PVector() };
      vTemp[0].x = cosine * velocity.x + sine * velocity.y;
      vTemp[0].y = cosine * velocity.y - sine * velocity.x;
      vTemp[1].x = cosine * other.velocity.x + sine * other.velocity.y;
      vTemp[1].y = cosine * other.velocity.y - sine * other.velocity.x;

      PVector[] vFinal = { new PVector(), new PVector() };
      vFinal[0].x = ((m - other.m) * vTemp[0].x + 2 * other.m * vTemp[1].x) / (m + other.m);
      vFinal[0].y = vTemp[0].y;
      vFinal[1].x = ((other.m - m) * vTemp[1].x + 2 * m * vTemp[0].x) / (m + other.m);
      vFinal[1].y = vTemp[1].y;

      bTemp[0].x += vFinal[0].x;
      bTemp[1].x += vFinal[1].x;

      PVector[] bFinal = { new PVector(), new PVector() };
      bFinal[0].x = cosine * bTemp[0].x - sine * bTemp[0].y;
      bFinal[0].y = cosine * bTemp[0].y + sine * bTemp[0].x;
      bFinal[1].x = cosine * bTemp[1].x - sine * bTemp[1].y;
      bFinal[1].y = cosine * bTemp[1].y + sine * bTemp[1].x;

      other.position.x = position.x + bFinal[1].x;
      other.position.y = position.y + bFinal[1].y;
      position.add(bFinal[0]);

      float overlap = (r + other.r) - bVectMag;
      position.x -= cos(theta) * overlap;
      position.y -= sin(theta) * overlap;

      velocity.x = cosine * vFinal[0].x - sine * vFinal[0].y;
      velocity.y = cosine * vFinal[0].y + sine * vFinal[0].x;
      other.velocity.x = cosine * vFinal[1].x - sine * vFinal[1].y;
      other.velocity.y = cosine * vFinal[1].y + sine * vFinal[1].x;

      flash = min(100, flash + 40);
      other.flash = min(100, other.flash + 40);
    }
    return collision;
  }

  void display() {
    float spd = velocity.mag();
    float brightness = constrain(map(spd, 0, 3.5, 35, 100) + flash * 0.4, 0, 100);
    float alpha = map(spd, 0, 3.5, 12, 65);

    // 色相：以 baseHue 为中心，速度略微改变偏移（快的稍偏蓝紫）
    float hueShift = map(spd, 0, 3.5, -6, 8);
    float h = (baseHue + hueShift) % 360;
    float sat = 45 + spd * 12;
    float bri = brightness * globalPulse * 0.68; // 整体亮度降低到 68%


    // 粗大柔光外晕：像星云的气体云团
    noStroke();
    fill(h, 40, bri * 0.50, alpha * 0.28);
    ellipse(position.x, position.y, r * 9.0, r * 9.0);

    // 中号柔光层：加强中心亮度
    fill(h, 45, bri, alpha * 0.55);
    ellipse(position.x, position.y, r * 5.5, r * 5.5);

    // 主体圆（核心亮点）
    fill(h, sat, 100, alpha * 0.9);
    ellipse(position.x, position.y, r * 2.4, r * 2.4);

    // 轻微拖尾线（很淡，更多是“光丝”的感觉）
    stroke(h, 30, bri, trailAlpha * 0.45);
    line(prev.x, prev.y, position.x, position.y);
  }
}
